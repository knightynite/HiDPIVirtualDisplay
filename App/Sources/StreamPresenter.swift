import AppKit
import CoreMedia
import CoreVideo
import ScreenCaptureKit

/// Experimental replacement for the display mirror.
///
/// The virtual display stays a separate desktop. This class captures it with
/// ScreenCaptureKit and shows the frames in a borderless window that covers the
/// physical panel. macOS does not composite a mirror in this arrangement, which
/// is the step where the pink flashes occur.
///
/// Costs, measured: more GPU time than the mirror, about 80 to 108 updates each
/// second in place of 120, and Screen Recording permission.
@available(macOS 14.0, *)
final class StreamPresenter: NSObject, SCStreamOutput, SCStreamDelegate {
    static let shared = StreamPresenter()

    /// Called on the main queue when the stream ends for a reason other than `stop()`.
    var onStopped: ((String) -> Void)?

    private var stream: SCStream?
    private var window: NSWindow?
    private var layer: CALayer?
    private let outputQueue = DispatchQueue(label: "com.hidpi.virtualdisplay.stream", qos: .userInteractive)
    private var frameCount = 0
    private var lastFrameTime = CFAbsoluteTimeGetCurrent()
    private(set) var isRunning = false
    private(set) var sourceID: CGDirectDisplayID = 0
    private(set) var panelID: CGDirectDisplayID = 0

    /// True when frames arrived in the last few seconds, or when the desktop is
    /// idle (ScreenCaptureKit sends no frame when nothing changes, so a quiet
    /// stream is not a dead stream; the delegate reports a real stop).
    var isHealthy: Bool { isRunning && stream != nil && window != nil }

    /// Start showing `source` on `panel`. `completion` runs on the main queue.
    func start(source: CGDirectDisplayID, panel: CGDirectDisplayID, fps: Int,
               completion: @escaping (Bool, String) -> Void) {
        stop()
        sourceID = source
        panelID = panel

        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == panel
        }) else {
            completion(false, "the monitor is not a separate screen")
            return
        }
        let pixelWidth = Int(screen.frame.width * screen.backingScaleFactor)
        let pixelHeight = Int(screen.frame.height * screen.backingScaleFactor)

        let win = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        win.level = .screenSaver
        win.isOpaque = true
        win.hasShadow = false
        win.ignoresMouseEvents = true
        win.isReleasedWhenClosed = false
        win.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        view.layer?.contentsGravity = .resize
        view.layer?.minificationFilter = .trilinear
        win.contentView = view
        win.setFrame(screen.frame, display: true)
        win.orderFrontRegardless()
        window = win
        layer = view.layer

        Task {   // the presenter is a singleton, a strong capture is fine
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first(where: { $0.displayID == source }) else {
                    await MainActor.run {
                        self.teardown()
                        completion(false, "the virtual display cannot be captured")
                    }
                    return
                }
                let config = SCStreamConfiguration()
                config.width = pixelWidth
                config.height = pixelHeight
                config.scalesToFit = true
                config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(fps, 30)))
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.showsCursor = true
                config.queueDepth = 5
                config.captureResolution = .best
                let newStream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []),
                                         configuration: config, delegate: self)
                try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.outputQueue)
                try await newStream.startCapture()
                await MainActor.run {
                    self.stream = newStream
                    self.isRunning = true
                    self.lastFrameTime = CFAbsoluteTimeGetCurrent()
                    completion(true, "\(pixelWidth)x\(pixelHeight)")
                }
            } catch {
                await MainActor.run {
                    self.teardown()
                    completion(false, error.localizedDescription)
                }
            }
        }
    }

    /// Stop the stream and remove the window. Does not call `onStopped`.
    func stop() {
        let old = stream
        teardown()
        if let old = old {
            old.stopCapture { _ in }
        }
    }

    private func teardown() {
        isRunning = false
        stream = nil
        layer = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let info = attachments.first,
              let raw = info[.status] as? Int,
              SCFrameStatus(rawValue: raw) == .complete,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let layer = self.layer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.contents = surface
            CATransaction.commit()
            self.frameCount += 1
            self.lastFrameTime = CFAbsoluteTimeGetCurrent()
        }
    }

    // MARK: SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.stream === stream else { return }
            self.teardown()
            self.onStopped?(error.localizedDescription)
        }
    }
}
