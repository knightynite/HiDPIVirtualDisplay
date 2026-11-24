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
    /// Changes on each start() and stop(). A start that finds a different value
    /// after an await was cancelled and must not touch the current session.
    private var session = 0
    private var pendingCompletion: ((Bool, String) -> Void)?
    private var pendingDetail = ""
    private var lastCallbackTime = CFAbsoluteTimeGetCurrent()
    private var sawIdleFrame = false
    private(set) var isRunning = false
    private(set) var sourceID: CGDirectDisplayID = 0
    private(set) var panelID: CGDirectDisplayID = 0

    /// True when the stream runs, the window still covers the panel, and the
    /// stream is not silent. A still desktop is not silence when the system
    /// sends idle callbacks, so the silence test applies only after one was seen.
    var isHealthy: Bool {
        guard isRunning, stream != nil, let window = window else { return false }
        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == panelID
        }), screen.frame == window.frame else { return false }
        if sawIdleFrame && CFAbsoluteTimeGetCurrent() - lastCallbackTime > 10 { return false }
        return true
    }

    /// Start showing `source` on `panel`. `completion` runs on the main queue.
    func start(source: CGDirectDisplayID, panel: CGDirectDisplayID, fps: Int,
               completion: @escaping (Bool, String) -> Void) {
        stop()
        session += 1
        let mySession = session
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
                        guard mySession == self.session else { return }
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
                // Publish the stream before the await so that stop() can reach it.
                let current = await MainActor.run { () -> Bool in
                    guard mySession == self.session else { return false }
                    self.stream = newStream
                    self.sawIdleFrame = false
                    self.pendingDetail = "\(pixelWidth)x\(pixelHeight)"
                    self.pendingCompletion = completion
                    return true
                }
                guard current else { return }
                try await newStream.startCapture()
                await MainActor.run {
                    guard mySession == self.session else {
                        newStream.stopCapture { _ in }
                        return
                    }
                    self.isRunning = true
                    self.lastCallbackTime = CFAbsoluteTimeGetCurrent()
                    self.armFirstPictureTimeout(session: mySession)
                }
            } catch {
                await MainActor.run {
                    guard mySession == self.session else { return }
                    self.teardown()
                    completion(false, error.localizedDescription)
                }
            }
        }
    }

    /// Success is reported on the first picture. A stream that starts and
    /// shows nothing must not hide the desktop.
    private func armFirstPictureTimeout(session armed: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            guard let self = self, armed == self.session,
                  let pending = self.pendingCompletion else { return }
            self.stop()
            pending(false, "no picture arrived")
        }
    }

    /// Stop the stream and remove the window. Does not call `onStopped`.
    func stop() {
        session += 1
        let old = stream
        teardown()
        if let old = old {
            old.stopCapture { _ in }
        }
    }

    private func teardown() {
        isRunning = false
        pendingCompletion = nil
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
              let status = SCFrameStatus(rawValue: raw) else { return }
        guard status == .complete,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() else {
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.stream === stream else { return }
                self.lastCallbackTime = CFAbsoluteTimeGetCurrent()
                if status == .idle { self.sawIdleFrame = true }
            }
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.stream === stream, let layer = self.layer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.contents = surface
            CATransaction.commit()
            self.lastCallbackTime = CFAbsoluteTimeGetCurrent()
            if let pending = self.pendingCompletion {
                self.pendingCompletion = nil
                pending(true, self.pendingDetail)
            }
        }
    }

    // MARK: SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.stream === stream else { return }
            let pending = self.pendingCompletion
            self.session += 1
            self.teardown()
            if let pending = pending {
                pending(false, error.localizedDescription)   // stopped before the first picture
            } else {
                self.onStopped?(error.localizedDescription)
            }
        }
    }
}
