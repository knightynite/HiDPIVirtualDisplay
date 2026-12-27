// MonitorTools.swift
// Monitor controls over DDC/CI, a link readout, and a pink-box risk estimate.
//
// Everything here is read from the I/O Registry or sent over the display's
// I2C channel through IOAVService. IOAVService is private API, so its symbols
// are resolved at run time: if a macOS release drops them, the Monitor
// Controls menu says the controls are unavailable and the rest of the app is
// unaffected. The controls are experimental and are offered for a G9 only.

import AppKit
import CoreGraphics
import Foundation
import IOKit

// MARK: - Context handed over by the app delegate

struct MonitorContext {
    var displayID: CGDirectDisplayID = 0   // physical panel
    var vendor: UInt32 = 0
    var model: UInt32 = 0
    var hiDPIActive = false
    var streamActive = false               // the stream shows the virtual display, not a mirror
    var virtualWidth = 0                   // framebuffer pixels of the virtual display
    var virtualHeight = 0
    var nativeWidth = 0                    // panel native pixels (0 = unknown)
    var nativeHeight = 0
    var refreshRate: Double = 0
    var isG9 = false                       // the monitor controls are offered for a G9 only
    var gateVendor: UInt32 = 0             // the monitor that the G9 check named. DDC/CI
    var gateModel: UInt32 = 0              // commands go to this vendor and model only.
    var hasShapeOfG9 = false               // a G9, or another monitor with its shape
    var isWide = false                     // these, or for example 3840x1200

    /// 32:9 in native pixels. A small side display can have this shape too (2560x720), and it does not count.
    static func isShapeOfG9(width: Int, height: Int) -> Bool { return width >= 3840 && width * 9 == height * 32 }

    /// A Samsung panel with the native size of a G9 (57": 7680x2160, 49": 5120x1440),
    /// or with a product ID that the 57" G9 was seen to report. The ID changes
    /// with the connection and the mode (0x7476 and 0x747A on DisplayPort,
    /// 0x73D0 on HDMI), and a slow link may not offer the native size.
    static func isG9Panel(vendor: UInt32, model: UInt32, nativeWidth: Int, nativeHeight: Int) -> Bool {
        guard vendor == 0x4C2D else { return false }   // "SAM"
        if (nativeWidth == 7680 && nativeHeight == 2160) || (nativeWidth == 5120 && nativeHeight == 1440) { return true }
        return g9ProductIDs.contains(model)
    }

    /// The product IDs that the 57" G9 was seen to report.
    static let g9ProductIDs: Set<UInt32> = [0x7476, 0x747A, 0x73D0]

    /// macOS gives these values for the vendor of a display that it cannot read:
    /// 0, 'unkn', and 0xFFFFFFFF for a display that is not in its list.
    static func vendorIsUnreadable(_ vendor: UInt32) -> Bool {
        vendor == 0 || vendor == 0x756E6B6E || vendor == 0xFFFFFFFF
    }

    /// The vendor and model for the G9 check. A mirrored panel can be offline,
    /// and its vendor is then not readable. The preset was applied to the saved
    /// monitor, so that one counts then. A monitor of another make that reads
    /// correctly never passes on the saved identity.
    static func gateIdentity(liveVendor: UInt32, liveModel: UInt32, mirrored: Bool,
                             savedVendor: UInt32?, savedModel: UInt32?) -> (vendor: UInt32, model: UInt32) {
        if mirrored, vendorIsUnreadable(liveVendor), let vendor = savedVendor, let model = savedModel {
            return (vendor, model)
        }
        return (liveVendor, liveModel)
    }
}

// MARK: - DDC/CI

/// DDC/CI over IOAVService (Apple Silicon display path).
///
/// Measured on a G95NC: the panel answers over the built-in HDMI port and
/// stays silent over DisplayPort. A reply can lag the request (a read 10 ms
/// after the write returned the previous code's answer), so every reply is
/// checked against the requested code and retried.
final class DDCControl {
    static let shared = DDCControl()

    struct Value { let current: Int; let maximum: Int }

    private typealias CreateFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias I2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private let createFn: CreateFn?
    private let readFn: I2CFn?
    private let writeFn: I2CFn?

    /// All I2C traffic runs here, one transaction at a time.
    let queue = DispatchQueue(label: "com.hidpi.virtualdisplay.ddc")

    private var service: CFTypeRef?
    private var pending: [UInt8: Int] = [:]
    private var draining = false
    private let pendingLock = NSLock()

    private init() {
        let handle = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        func sym<T>(_ name: String, _ type: T.Type) -> T? {
            guard let p = dlsym(handle, name) else { return nil }
            return unsafeBitCast(p, to: type)
        }
        createFn = sym("IOAVServiceCreateWithService", CreateFn.self)
        readFn = sym("IOAVServiceReadI2C", I2CFn.self)
        writeFn = sym("IOAVServiceWriteI2C", I2CFn.self)
    }

    /// The EDID vendor and model of the monitor that `open` connected to.
    private(set) var openedEDID: (vendor: UInt32, model: UInt32)?

    /// Find the external AV service whose EDID matches the panel. Call on `queue`.
    /// Only a Samsung EDID with the vendor and model that the caller names is accepted.
    /// The function reads every external EDID first, because a 57" G9 on two
    /// cables shows two EDIDs and only one of them has the model of the caller.
    @discardableResult
    func open(vendor: UInt32, model: UInt32) -> Bool {
        service = nil
        guard let createFn = createFn, let readFn = readFn else { return false }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else {
            return false
        }
        defer { IOObjectRelease(iterator) }
        openedEDID = nil
        var found: [(av: CFTypeRef, vendor: UInt32, model: UInt32)] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            guard location == "External", let av = createFn(kCFAllocatorDefault, entry)?.takeRetainedValue() else { continue }
            var edid = [UInt8](repeating: 0xAA, count: 128)
            guard readFn(av, 0x50, 0x00, &edid, 128) == KERN_SUCCESS,
                  Array(edid[0..<8]) == [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00] else { continue }
            let edidVendor = (UInt32(edid[8]) << 8) | UInt32(edid[9])
            let edidModel = UInt32(edid[10]) | (UInt32(edid[11]) << 8)
            found.append((av, edidVendor, edidModel))
        }
        guard let index = DDCControl.pickEDID(found.map { ($0.vendor, $0.model) }, vendor: vendor, model: model) else {
            return false
        }
        service = found[index].av
        openedEDID = (found[index].vendor, found[index].model)
        return true
    }

    /// Which of the connected EDIDs gets the commands: the index, or nil for none.
    /// The EDID with the model that the caller names is first. A 57" G9 on two
    /// cables shows one EDID for each cable, with two product IDs, and the
    /// monitor answers DDC/CI on one of them only. Without that EDID, the first
    /// EDID with another product ID of the 57" G9 gets the commands.
    static func pickEDID(_ edids: [(vendor: UInt32, model: UInt32)], vendor: UInt32, model: UInt32) -> Int? {
        var otherID: Int?
        for (index, edid) in edids.enumerated() {
            switch edidMatch(edidVendor: edid.vendor, edidModel: edid.model, vendor: vendor, model: model) {
            case .exact: return index
            case .otherG9ID: if otherID == nil { otherID = index }
            case .none: break
            }
        }
        return otherID
    }

    enum EDIDMatch { case exact, otherG9ID, none }

    /// May the monitor with this EDID get DDC/CI commands? Only a Samsung EDID
    /// with the vendor and model that the caller names. The controls are for a
    /// G9, and the caller's check can rest on a saved monitor while another
    /// monitor is connected. A caller that cannot name the panel gets no
    /// monitor: a second Samsung monitor must not get the commands.
    /// The 57" G9 changes its product ID with the connection and the mode, so a
    /// saved ID can be an older ID of the same monitor. Those IDs count as one model,
    /// but `pickEDID` takes an EDID with the same ID first.
    static func edidMatch(edidVendor: UInt32, edidModel: UInt32, vendor: UInt32, model: UInt32) -> EDIDMatch {
        guard edidVendor == 0x4C2D, vendor == 0x4C2D else { return .none }
        if edidModel == model { return .exact }
        let ids = MonitorContext.g9ProductIDs
        return ids.contains(edidModel) && ids.contains(model) ? .otherG9ID : .none
    }

    /// Read one VCP code. Call on `queue`. nil = no valid answer or unsupported.
    func read(_ code: UInt8) -> Value? {
        guard let av = service, let readFn = readFn, let writeFn = writeFn else { return nil }
        var request: [UInt8] = [0x82, 0x01, code, 0]
        request[3] = 0x6E ^ 0x51 ^ request[0] ^ request[1] ^ request[2]
        for attempt in 0..<4 {
            guard writeFn(av, 0x37, 0x51, &request, 4) == KERN_SUCCESS else { return nil }
            usleep(attempt == 0 ? 50_000 : 80_000)
            var reply = [UInt8](repeating: 0xAA, count: 11)
            guard readFn(av, 0x37, 0x51, &reply, 11) == KERN_SUCCESS else { return nil }
            var checksum: UInt8 = 0x50
            for byte in reply[0..<10] { checksum ^= byte }
            let valid = reply[0] == 0x6E && (reply[1] & 0x7F) == 8 && reply[2] == 0x02 &&
                        reply[4] == code && checksum == reply[10]
            if valid {
                if reply[3] != 0 { return nil }  // monitor says: unsupported VCP code
                return Value(current: (Int(reply[8]) << 8) | Int(reply[9]),
                             maximum: (Int(reply[6]) << 8) | Int(reply[7]))
            }
            usleep(40_000)
        }
        return nil
    }

    /// Write one VCP code. Call on `queue`.
    @discardableResult
    func write(_ code: UInt8, _ value: Int) -> Bool {
        guard let av = service, let writeFn = writeFn else { return false }
        let v = max(0, min(value, 0xFFFF))
        var request: [UInt8] = [0x84, 0x03, code, UInt8(v >> 8), UInt8(v & 0xFF), 0]
        request[5] = 0x6E ^ 0x51 ^ request[0] ^ request[1] ^ request[2] ^ request[3] ^ request[4]
        let ok = writeFn(av, 0x37, 0x51, &request, 6) == KERN_SUCCESS
        usleep(50_000)
        return ok
    }

    /// Slider drags produce many values. Keep only the newest per code and
    /// send them one at a time, so the monitor is never flooded.
    func writeCoalesced(_ code: UInt8, _ value: Int) {
        pendingLock.lock()
        pending[code] = value
        let start = !draining
        if start { draining = true }
        pendingLock.unlock()
        guard start else { return }
        queue.async { [self] in
            while true {
                pendingLock.lock()
                guard let (nextCode, nextValue) = pending.first else {
                    draining = false
                    pendingLock.unlock()
                    return
                }
                pending.removeValue(forKey: nextCode)
                pendingLock.unlock()
                write(nextCode, nextValue)
            }
        }
    }
}

// MARK: - Link readout

struct LinkInfo {
    var rateDescription = ""        // "8.1 Gbps (HBR3)"
    var laneRateHz: Double = 0
    var lanes = 0
    var maxLanes = 0
    var builtInPort = ""            // "HDMI" when the Mac's HDMI port is in use
    var sinkMaxFRLGbps = 0          // monitor's HDMI limit from its EDID, 0 = not stated
    var sinkSupportsDSC = false

    /// Usable bit rate of the DisplayPort link after line coding.
    var payloadGbps: Double {
        guard laneRateHz > 0, lanes > 0 else { return 0 }
        // HBR rates use 8b/10b coding, UHBR rates use 128b/132b.
        let efficiency = laneRateHz >= 10e9 ? 128.0 / 132.0 : 0.8
        return laneRateHz * Double(lanes) * efficiency / 1e9
    }

    /// The trained DisplayPort link for the panel, as macOS publishes it.
    /// On the built-in HDMI port this is the leg from the Mac to its HDMI
    /// converter; the rate trained on the HDMI cable is not published.
    static func read(model: UInt32) -> LinkInfo? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPortTransportStateDisplayPort"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var candidates: [(matches: Bool, info: LinkInfo)] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            var unmanaged: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(entry, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let props = unmanaged?.takeRetainedValue() as? [String: Any],
                  (props["Active"] as? Bool) == true else { continue }
            var info = LinkInfo()
            info.rateDescription = props["LinkRateDescription"] as? String ?? ""
            info.lanes = (props["LaneCount"] as? NSNumber)?.intValue ?? 0
            info.maxLanes = (props["MaxLaneCount"] as? NSNumber)?.intValue ?? 0
            // Published as a set; take the fastest entry.
            let rawRates = props["NominalSignalingFrequenciesHz"]
            let rates = (rawRates as? [NSNumber]) ?? ((rawRates as? NSSet)?.allObjects as? [NSNumber]) ?? []
            info.laneRateHz = rates.map { $0.doubleValue }.max() ?? 0
            info.builtInPort = props["ParentBuiltInPortTypeDescription"] as? String ?? ""
            if let edid = props["EDID"] as? Data {
                (info.sinkMaxFRLGbps, info.sinkSupportsDSC) = hdmiLimits(edid: [UInt8](edid))
            }
            guard info.lanes > 0 else { continue }
            let productID = (props["ProductID"] as? NSNumber)?.uint32Value ?? 0
            candidates.append((model != 0 && productID == model, info))
        }
        return (candidates.first { $0.matches } ?? (candidates.count == 1 ? candidates.first : nil))?.info
    }

    /// Max_FRL_Rate and DSC support from the HDMI Forum data block.
    private static func hdmiLimits(edid: [UInt8]) -> (Int, Bool) {
        let frlGbps = [0, 9, 18, 24, 32, 40, 48]
        var block = 1
        while (block + 1) * 128 <= edid.count {
            let base = block * 128
            block += 1
            guard edid[base] == 0x02 else { continue }  // CTA-861 extension
            let end = base + min(Int(edid[base + 2]), 127)
            var i = base + 4
            while i < end {
                let tag = edid[i] >> 5
                let length = Int(edid[i] & 0x1F)
                let body = Array(edid[(i + 1)..<min(i + 1 + length, edid.count)])
                if tag == 3 && body.count >= 7 && body[0] == 0xD8 && body[1] == 0x5D && body[2] == 0xC4 {
                    let rate = Int(body[6] >> 4)
                    let dsc = body.count >= 11 && (body[10] & 0x80) != 0
                    return (rate < frlGbps.count ? frlGbps[rate] : 0, dsc)
                }
                i += 1 + length
            }
        }
        return (0, false)
    }
}

// MARK: - Pink-box risk estimate

/// Pink flashes around changing UI come from the mirror that shows the virtual
/// display on the panel. There is no counter for them, so this is an estimate
/// from the settings in use, built on camera counts from three Macs (a base M5,
/// a base M6 and an M4 Max on a 7680x2160 panel, one run per setting):
/// every mirrored preset flashed at 120 Hz when Spotlight animated under full
/// GPU load on at least one of them, the base M5 also flashed with Spotlight
/// alone and showed a few thin lines at 60 Hz, a smaller preset was no better,
/// and the panel's own modes never flashed. 60 Hz gives fewer flashes, but not
/// none: the M4 Max with a busy GPU had 11 in one run, and a user with a base M5
/// saw pink boxes in 1 and black boxes in 3 of 10 Spotlight openings (issue
/// #11). See docs/pink-flashes.md.
struct ArtifactRisk {
    enum Level { case none, low, possible, high }
    var level: Level = .none
    var headline = ""
    var advice: [String] = []

    static func isBaseChip() -> Bool {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else { return false }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else { return false }
        let brand = String(cString: buffer)
        guard brand.hasPrefix("Apple M") else { return false }
        return !(brand.contains("Pro") || brand.contains("Max") || brand.contains("Ultra"))
    }

    /// GPU utilization in percent, nil when the driver does not publish it.
    static func gpuUtilization() -> Int? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var best: Int?
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard let stats = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? [String: Any],
                  let value = (stats["Device Utilization %"] as? NSNumber)?.intValue else { continue }
            best = max(best ?? 0, value)
        }
        return best
    }

    static func estimate(_ context: MonitorContext, baseChip: Bool) -> ArtifactRisk {
        var risk = ArtifactRisk()
        // The numbers are for the mirror. The stream does not use one.
        guard !context.streamActive else { return risk }
        guard context.hiDPIActive, context.virtualWidth > 0, context.refreshRate > 0 else { return risk }
        let rate = Int(context.refreshRate.rounded())
        let pixelRate = Double(context.virtualWidth) * Double(context.virtualHeight) * context.refreshRate / 1e9
        let load = String(format: "%d×%d @ %d Hz (%.1f Gpx/s)", context.virtualWidth, context.virtualHeight, rate, pixelRate)

        let ownModes = "The 2.0x preset and \"5120×1440 at 1x\" use the monitor's own modes and do not flash"
        if rate > 60 {
            risk.level = .high
            risk.headline = baseChip
                ? "Pink flashes: can appear when Spotlight opens, for \(load)"
                : "Pink flashes: can appear when Spotlight opens under GPU load, for \(load)"
            risk.advice = ["Settings > Refresh Rate > 60 Hz gives fewer flashes", ownModes]
        } else if baseChip {
            risk.level = .possible
            risk.headline = "Pink flashes: a few are possible for \(load)"
            risk.advice = [ownModes]
        } else {
            risk.level = .low
            risk.headline = "Pink flashes: a few are possible under GPU load, for \(load)"
        }
        return risk
    }
}

// MARK: - Menu

/// A menu row holding a labelled slider for one VCP code.
private final class SliderRow: NSView {
    let code: UInt8
    private let slider = NSSlider()
    private let valueLabel = NSTextField(labelWithString: "")

    init(title: String, code: UInt8, value: DDCControl.Value) {
        self.code = code
        super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.menuFont(ofSize: 13)
        label.frame = NSRect(x: 20, y: 4, width: 78, height: 18)
        addSubview(label)

        slider.minValue = 0
        slider.maxValue = Double(max(value.maximum, 1))
        slider.doubleValue = Double(min(value.current, value.maximum))
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(changed)
        slider.frame = NSRect(x: 100, y: 3, width: 150, height: 20)
        addSubview(slider)

        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.frame = NSRect(x: 252, y: 4, width: 34, height: 18)
        valueLabel.stringValue = "\(Int(slider.doubleValue))"
        addSubview(valueLabel)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func changed() {
        let value = Int(slider.doubleValue.rounded())
        valueLabel.stringValue = "\(value)"
        DDCControl.shared.writeCoalesced(code, value)
    }
}

/// A read-only menu row drawn in the normal text colour. A disabled
/// NSMenuItem is drawn faded, which makes a readout hard to read.
private final class InfoRow: NSView {
    init(text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.menuFont(ofSize: 13)
        label.textColor = .labelColor
        label.sizeToFit()
        let width = max(label.frame.width + 28, 220)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 22))
        label.frame.origin = NSPoint(x: 14, y: (22 - label.frame.height) / 2)
        autoresizingMask = [.width]
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

/// Builds and refreshes two submenus: "Monitor" holds the DDC sliders and
/// "Diagnostics" holds the link readout and the artifact estimate. Each is
/// read when it opens, off the main thread, and filled in when the answer
/// is ready.
final class MonitorMenuController: NSObject, NSMenuDelegate {
    /// Supplies the panel and mirror state at the moment a menu opens.
    var contextProvider: (() -> MonitorContext)?

    private weak var controlsMenu: NSMenu?
    private weak var diagnosticsMenu: NSMenu?
    private var controlsGeneration = 0
    private var diagnosticsGeneration = 0
    private let controls: [(title: String, code: UInt8)] = [
        ("Brightness", 0x10), ("Contrast", 0x12), ("Volume", 0x62),
    ]

    func makeMenu() -> NSMenu {
        let menu = placeholderMenu("Reading monitor…")
        controlsMenu = menu
        return menu
    }

    func makeDiagnosticsMenu() -> NSMenu {
        let menu = placeholderMenu("Reading link…")
        diagnosticsMenu = menu
        return menu
    }

    private func placeholderMenu(_ text: String) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        menu.addItem(Self.info(text))
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard let context = contextProvider?() else { return }
        if menu === diagnosticsMenu {
            refreshDiagnostics(menu, context: context)
        } else {
            refreshControls(menu, context: context)
        }
    }

    private func refreshControls(_ menu: NSMenu, context: MonitorContext) {
        controlsGeneration += 1
        let generation = controlsGeneration
        let controls = self.controls
        DDCControl.shared.queue.async { [weak self] in
            var values: [(String, UInt8, DDCControl.Value)] = []
            // No DDC traffic to a monitor that is not a G9.
            if context.isG9, DDCControl.shared.open(vendor: context.gateVendor, model: context.gateModel) {
                for control in controls {
                    if let value = DDCControl.shared.read(control.code), value.maximum > 0 {
                        values.append((control.title, control.code, value))
                    }
                }
            }
            // .common keeps this running while the menu is tracking the mouse.
            RunLoop.main.perform(inModes: [.common]) {
                guard let self = self, generation == self.controlsGeneration else { return }
                menu.removeAllItems()
                if context.displayID == 0 {
                    menu.addItem(Self.info("No external monitor found"))
                } else if !context.isG9 {
                    menu.addItem(Self.info("Monitor controls are for Samsung G9 monitors"))
                } else if values.isEmpty {
                    menu.addItem(Self.info("Monitor controls: not available on this connection"))
                    menu.addItem(Self.info("The monitor did not answer DDC/CI. HDMI may work where DisplayPort does not"))
                } else {
                    for (title, code, value) in values {
                        let item = NSMenuItem()
                        item.view = SliderRow(title: title, code: code, value: value)
                        menu.addItem(item)
                    }
                }
            }
        }
    }

    private func refreshDiagnostics(_ menu: NSMenu, context: MonitorContext) {
        diagnosticsGeneration += 1
        let generation = diagnosticsGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let link = context.displayID != 0 ? LinkInfo.read(model: context.model) : nil
            let risk = ArtifactRisk.estimate(context, baseChip: ArtifactRisk.isBaseChip())
            let gpu = ArtifactRisk.gpuUtilization()
            RunLoop.main.perform(inModes: [.common]) {
                guard let self = self, generation == self.diagnosticsGeneration else { return }
                menu.removeAllItems()
                guard context.displayID != 0 else {
                    menu.addItem(Self.info("No external monitor found"))
                    return
                }
                for line in Self.infoLines(context: context, link: link, risk: risk, gpu: gpu) {
                    menu.addItem(line.map(Self.info) ?? NSMenuItem.separator())
                }
            }
        }
    }

    /// The read-only diagnostic rows. nil is a separator.
    static func infoLines(context: MonitorContext, link: LinkInfo?, risk: ArtifactRisk, gpu: Int?) -> [String?] {
        var lines: [String?] = []
        if let link = link {
            let name = link.rateDescription.isEmpty ? "DisplayPort" : "DisplayPort \(link.rateDescription)"
            lines.append(String(format: "Link: %@ × %d lanes = %.1f Gbit/s usable", name, link.lanes, link.payloadGbps))
            if link.maxLanes > link.lanes {
                lines.append("⚠ Only \(link.lanes) of \(link.maxLanes) lanes trained. Check the cable, dock or adapter")
            }
            if link.builtInPort == "HDMI" {
                lines.append("Built-in HDMI port: this is the Mac's internal link")
                lines.append("macOS does not report the rate on the HDMI cable")
                if link.sinkMaxFRLGbps > 0 {
                    lines.append("Monitor HDMI limit: \(link.sinkMaxFRLGbps) Gbit/s" + (link.sinkSupportsDSC ? ", compression (DSC) supported" : ""))
                }
            }
            if context.nativeWidth > 0, context.refreshRate > 0, link.payloadGbps > 0 {
                // 24 bits per pixel, active pixels only: a floor, not the exact figure.
                let needed = Double(context.nativeWidth) * Double(context.nativeHeight) * context.refreshRate * 24 / 1e9
                lines.append(String(format: "Panel signal %d×%d @ %d Hz needs at least %.1f Gbit/s",
                                    context.nativeWidth, context.nativeHeight, Int(context.refreshRate.rounded()), needed))
                lines.append(needed > link.payloadGbps ? "That is more than the link carries, so compression (DSC) is in use"
                                                       : "That fits the link without compression")
            }
        } else {
            lines.append("Link: not reported by macOS for this connection")
        }

        if risk.level != .none || context.streamActive || gpu != nil { lines.append(nil) }
        if context.streamActive {
            lines.append("Stream in Place of Mirror is on. It shows the virtual display without the mirror")
        }
        if risk.level != .none {
            lines.append((risk.level == .high ? "⚠ " : "") + risk.headline)
            for line in risk.advice { lines.append("   " + line) }
        }
        if let gpu = gpu {
            lines.append("GPU load now: \(gpu)%" + (gpu >= 85 ? " (high)" : ""))
        }
        if risk.level != .none {
            lines.append("Estimate from your settings. The app cannot detect the flashes")
        }
        return lines
    }

    /// Write the same readout to the log, so a bug report carries it.
    func logSnapshot(_ log: @escaping (String) -> Void) {
        guard let context = contextProvider?(), context.displayID != 0 else { return }
        let controls = self.controls
        DDCControl.shared.queue.async {
            var ddc = context.isG9 ? "DDC/CI: no answer" : "DDC/CI: not read, the monitor is not a G9"
            if context.isG9, DDCControl.shared.open(vendor: context.gateVendor, model: context.gateModel) {
                let parts = controls.compactMap { control -> String? in
                    guard let value = DDCControl.shared.read(control.code) else { return nil }
                    return "\(control.title.lowercased()) \(value.current)/\(value.maximum)"
                }
                if !parts.isEmpty { ddc = "DDC/CI: " + parts.joined(separator: ", ") }
                if let edid = DDCControl.shared.openedEDID {
                    ddc += String(format: " (EDID %04X:%04X)", edid.vendor, edid.model)
                }
            }
            let lines = Self.infoLines(context: context, link: LinkInfo.read(model: context.model),
                                       risk: ArtifactRisk.estimate(context, baseChip: ArtifactRisk.isBaseChip()),
                                       gpu: ArtifactRisk.gpuUtilization())
            let text = ([ddc] + lines.compactMap { $0?.trimmingCharacters(in: .whitespaces) }).joined(separator: " | ")
            DispatchQueue.main.async { log("Monitor: " + text) }
        }
    }

    private static func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.view = InfoRow(text: title)
        return item
    }
}
