// Stand-ins for the clock, the settings and the displays. The test script puts the
// real functions of the app between this file and cases.swift. Nothing here touches
// a display or a setting of the Mac.
import Foundation
import CoreGraphics

// ---------------------------------------------------------------- the clock
enum Clock {
    static var now = 0.0, order = 0
    static var process = 0                       // the running copy of the app, 0 = macOS and the user
    struct Event { let time: Double, order: Int, process: Int, run: () -> Void }
    static var events: [Event] = []
    static func after(_ delay: Double, process p: Int, _ run: @escaping () -> Void) {
        order += 1
        events.append(Event(time: now + max(0, delay), order: order, process: p, run: run))
    }
    static func run(_ seconds: Double) {
        let end = now + seconds
        while let i = events.indices.min(by: { (events[$0].time, events[$0].order) < (events[$1].time, events[$1].order) }),
              events[i].time <= end {
            let event = events.remove(at: i)
            now = max(now, event.time)
            if event.process != 0 && event.process != process { continue }   // from a copy that ended
            event.run()
        }
        now = end
    }
}
/// Without >= and ==, as the app must not use them: the first betas of macOS 27.2 miss such a function.
struct Date {
    var time = Clock.now
    static let distantPast = Date(time: -1e12), distantFuture = Date(time: 1e12)
    func addingTimeInterval(_ seconds: Double) -> Date { Date(time: time + seconds) }
    func timeIntervalSince(_ other: Date) -> Double { time - other.time }
}
struct DispatchTime {
    var time: Double
    static func now() -> DispatchTime { DispatchTime(time: Clock.now) }
    static func + (a: DispatchTime, seconds: Double) -> DispatchTime { DispatchTime(time: a.time + seconds) }
}
struct DispatchQueue {
    static let main = DispatchQueue()
    func asyncAfter(deadline: DispatchTime, execute: @escaping () -> Void) {
        Clock.after(deadline.time - Clock.now, process: Clock.process, execute)
    }
    func async(execute: @escaping () -> Void) { Clock.after(0, process: Clock.process, execute) }
}
final class Timer {
    var valid = true
    func invalidate() { valid = false }
    static func scheduledTimer(withTimeInterval seconds: Double, repeats: Bool, block: @escaping (Timer) -> Void) -> Timer {
        let timer = Timer()
        Clock.after(seconds, process: Clock.process) { if timer.valid { block(timer) } }
        return timer
    }
}
// ---------------------------------------------------------------- the settings, they outlive the app
final class UserDefaults {
    static let standard = UserDefaults()
    var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    func double(forKey key: String) -> Double { values[key] as? Double ?? 0 }
    func string(forKey key: String) -> String? { values[key] as? String }
    func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
    func removeObject(forKey key: String) { values[key] = nil }
}
struct NSMenuItem { let representedObject: Any? }
final class StatusWindowController {         // show(message:) and hide(after:) are those of the app
    static let shared = StatusWindowController()
    var windowsShown = 0
    func createAndShowWindow(message: String) { World.window = message; World.windowOpened = Clock.now; World.windows += 1 }
    func updateStatus(_ message: String) { if World.window != nil { World.window = message } }
    func hide() { World.window = nil }
}
var logLines: [String] = []
var showLog = false
func debugLog(_ text: String) { note("app", text) }
func note(_ who: String, _ text: String) {
    let line = String(format: "%9.1f  %@  %@", Clock.now, who.padding(toLength: 5, withPad: " ", startingAt: 0), text)
    logLines.append(line)
    if showLog { print("      " + line) }
}

// ---------------------------------------------------------------- the displays
struct Display {
    var id: UInt32, name: String, vendor: UInt32, model: UInt32, serial: UInt32
    var width = 2560, height = 1440              // size on the desktop, in points
    var native = CGSize(width: 3840, height: 2160), rate = 60.0, widthInMM = 600.0
    var nativeRates: [Double]?                   // of the native size, when they do not include the rate now
    var modeWithoutMirror: (Int, Int)?           // a mode with fewer pixels than the native size
    var builtIn = false
    var deepMirror = false                       // macOS takes it out of the display list in the mirror
    var x = 0, y = 0, online = true, mirrors: UInt32 = 0
    var sizeOfOtherApp: (Int, Int)?              // another app holds a mode of its own
    var captured = false                         // another app has it for itself
    var sizeInMirror: (Int, Int)?                // in the mirror it does not get the size of the virtual display
    var hasNativeModes = true                    // false: macOS does not give the list of its modes
    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
enum World {
    static var displays: [Display] = []          // the order is the order of the display list
    static var app: App?
    static var nextVirtualID: UInt32 = 100
    static var notifications = [0.1]             // delays of the change notifications
    static var virtualDisplaysEndAtOnce = true   // or only with the process
    static var mirrorFails: Set<String> = []
    static var mirrorFailures = 0                // the next n attempts fail
    static var heldOutOfMirror: Set<String> = [] // by another app: macOS accepts a mirror, and nothing changes (measured with a replay of PowerPoint's calls)
    static var creationFailures = 0              // the next n virtual displays are not made
    static var creationFailsWithOldOne = false   // while a virtual display of an earlier process is still there (measured on macOS 27.2.1 with the displays asleep)
    static var creationTakesMonitorAway = 0.0    // each new virtual display takes the G9 away for so long
    static var failureTakesMonitorAway = 0.0     // and so does each mirror that fails
    static var mirrorLasts = 0.0, mirrorEndIsTold = true     // each mirror ends by itself after so long, 0 = never
    static var creations = 0, panelModes: [String] = []
    static var refusalsAreChanges = false        // an attempt that fails sets the mode of the monitor and sets it back
    static var modeCorrectionWorks = true
    static var starts = 0
    static var mirrorCalls: [(time: Double, name: String)] = [], mirrorAttempts = 0
    static var placementsDuringOtherApp = 0, placementsAsleep = 0, placements = 0, overlaps: [String] = []
    static var oldMirror: String?                // macOS remembers a mirror on this display for the time without the G9 (measured on macOS 27.2.1)
    static var mirrorsEnded: [String] = []       // by the app
    static var window: String?, windowOpened = 0.0, windows = 0      // the small window with the status
    static var leavesListInCall = false          // a display with deepMirror: in the call and not 3 s later. Nobody has seen it
    static var asMeasured = false                // see notifyMirror, placeholder and mirrorAgain
    static var inHandler = false, inMirrorBefore: [String: String] = [:]
    static var leavesAtRead = 0                  // the G9 goes away just before the app reads the display list for the n-th time
    // The layout that macOS picks when the set of displays changes. It is not the user's.
    static var macOSLayout: () -> Void = defaultLayout

    static func reset() {
        displays = []; app = nil; nextVirtualID = 100; notifications = [0.1]; virtualDisplaysEndAtOnce = true
        mirrorFails = []; mirrorFailures = 0; refusalsAreChanges = false; modeCorrectionWorks = true; starts = 0; mirrorCalls = []; mirrorAttempts = 0
        placementsDuringOtherApp = 0; placementsAsleep = 0; placements = 0; overlaps = []; macOSLayout = defaultLayout
        oldMirror = nil; mirrorsEnded = []; window = nil; windows = 0; leavesListInCall = false; inHandler = false; inMirrorBefore = [:]; leavesAtRead = 0
        heldOutOfMirror = []; creationFailures = 0; creationFailsWithOldOne = false; creationTakesMonitorAway = 0; creations = 0; panelModes = []
        failureTakesMonitorAway = 0; mirrorLasts = 0; mirrorEndIsTold = true
        logLines = []
        Clock.events = []; Clock.process += 1
    }
    static func index(_ id: UInt32) -> Int? { displays.firstIndex { $0.id == id } }
    static func named(_ name: String) -> Display? { displays.first { $0.name == name } }
    static func change(_ name: String, _ edit: (inout Display) -> Void) {
        for i in displays.indices where displays[i].name == name { edit(&displays[i]) }
    }
    /// Then macOS refuses each change by another app, also of the other displays (measured on macOS 27.2.1).
    static var someCaptured: Bool { displays.contains { $0.captured } }
    static var visible: [Display] { displays.filter { $0.online && $0.mirrors == 0 } }
    /// macOS picks: the built-in display is the main display, all others in a row to the right.
    static func defaultLayout() {
        var x = 0
        let row = visible.sorted { ($0.builtIn ? 0 : 1, $0.vendor == 0x1234 ? 0 : 1, $0.id) < ($1.builtIn ? 0 : 1, $1.vendor == 0x1234 ? 0 : 1, $1.id) }
        for d in row { let i = index(d.id)!; displays[i].x = x; displays[i].y = 0; x += d.width }
    }
    static func notify(_ why: String) {
        note("macOS", why)
        for delay in notifications { Clock.after(delay, process: 0) { tellTheApp() } }
    }
    static func tellTheApp() { let outer = inHandler; inHandler = true; app?.handleDisplayConfigurationChange(); inHandler = outer }

    // Three things that the logs of a Mac with a 57" G9 show (macOS 27.2).
    /// The change by a mirror is told inside the call of the app (19 of 19 setups). It is told later when the app makes the call in the handler of a change (4 of 4).
    static func notifyMirror(_ why: String) {
        guard asMeasured, !inHandler, !notifications.isEmpty else { return notify(why) }
        note("macOS", why); tellTheApp()
    }
    /// Without another display, one without an identity is in the list.
    static func placeholder() {
        displays.removeAll { $0.name == "placeholder" }
        guard asMeasured, displays.isEmpty else { return }
        nextVirtualID += 1
        displays.append(Display(id: nextVirtualID, name: "placeholder", vendor: 0x756E6B6E, model: 0x717, serial: 0, width: 1920, height: 1080, native: CGSize(width: 1920, height: 1080), widthInMM: 677))
    }
    /// A monitor that left in the mirror is in the mirror of a new virtual display again, when the same displays are there. Not after the app ended the mirror.
    /// A return to the same virtual display is the choice of the case, see mirrorBack. In the log, the G9 was in the mirror by itself 26 of 28 times.
    static var setOfDisplays: String { displays.map { $0.name }.sorted().joined(separator: "+") }
    static func mirrorAgain(_ virtual: UInt32) {
        guard asMeasured, let name = inMirrorBefore[setOfDisplays], let i = displays.firstIndex(where: { $0.name == name && $0.online && $0.mirrors == 0 }),
              !someCaptured, !mirrorFails.contains(name), !heldOutOfMirror.contains(name) else { return }
        displays[i].mirrors = virtual
        note("macOS", "\(name) is in the mirror of the new virtual display by itself")
    }
    static func bounds(_ id: UInt32) -> CGRect {
        guard let i = index(id) else { return .zero }
        let d = displays[i]
        if !d.online { return CGRect(x: 0, y: 0, width: 1, height: 1) }        // measured on a Mac
        let place = d.mirrors != 0 ? displays.first { $0.id == d.mirrors } ?? d : d
        let size = d.sizeOfOtherApp ?? (d.mirrors != 0 ? d.sizeInMirror : nil) ?? (place.width, place.height)
        return CGRect(x: place.x, y: place.y, width: size.0, height: size.1)
    }

    // what the user, the cables and macOS do
    static func plug(_ d: Display, mirrorBack: Bool = false) {
        var d = d
        d.online = true
        d.mirrors = mirrorBack ? named("virtual")?.id ?? 0 : 0
        if d.name == "G9", let name = oldMirror { change(name) { $0.mirrors = 0 } }     // macOS remembers each set of displays for itself
        if let i = index(d.id) { displays[i] = d } else { displays.append(d) }
        placeholder(); macOSLayout()
        notify("+ \(d.name)\(mirrorBack ? ", macOS puts the mirror back" : "")")
    }
    static func unplug(_ names: String...) {
        displays.removeAll { names.contains($0.name) }
        placeholder(); macOSLayout()
        notify("- \(names.joined(separator: ", "))")
        Clock.after(0.2, process: 0) { repeatOldMirror() }
    }
    static func dropOut(after delay: Double, for seconds: Double) {
        guard seconds > 0, let g9 = named("G9") else { return }
        Clock.after(delay, process: 0) { unplug("G9") }
        Clock.after(delay + seconds, process: 0) { plug(g9) }
    }
    static func repeatOldMirror() {
        guard let name = oldMirror, let i = displays.firstIndex(where: { $0.name == name && $0.online && $0.mirrors == 0 }),
              let v = named("virtual"), !displays.contains(where: { $0.vendor == 0x4C2D }) else { return }
        displays[i].mirrors = v.id
        macOSLayout()
        notify("macOS puts the mirror on \(name), as with an older version")
    }
    /// The user drags displays: places from the virtual display (or the monitor), and the main display.
    static func arrange(_ places: [String: (Int, Int)], main: String) {
        guard let anchor = visible.first(where: { $0.vendor == 0x1234 }) ?? visible.first(where: { $0.name == "G9" }) else { return }
        for (name, place) in places { change(name) { $0.x = anchor.x + place.0; $0.y = anchor.y + place.1 } }
        let origin = main == "G9" ? anchor : named(main)!
        for i in displays.indices where displays[i].mirrors == 0 { displays[i].x -= origin.x; displays[i].y -= origin.y }
        notify("the user moves the displays")
    }
    static func startApp() {
        starts += 1
        Clock.process += 1
        note("macOS", "=== start of the app")
        app = App()
        app!.launch()
    }
    static func endApp() {
        note("macOS", "=== end of the app")
        app = nil; window = nil
        Clock.process += 1
        let gone = displays.filter { $0.vendor == 0x1234 && $0.name != "old virtual" }.map { $0.id }      // macOS removes that one later
        displays.removeAll { gone.contains($0.id) }
        for i in displays.indices where gone.contains(displays[i].mirrors) { displays[i].mirrors = 0; displays[i].online = true }
        placeholder(); macOSLayout()
    }

    // what the tests look at
    static var mirrored: [String] { displays.filter { d in d.mirrors != 0 && displays.contains { $0.id == d.mirrors && $0.vendor == 0x1234 } }.map { $0.name }.sorted() }
    static var main: String { visible.first { $0.x == 0 && $0.y == 0 }?.name ?? "nobody" }
    static func place(_ name: String) -> (Int, Int)? {
        guard let d = named(name), d.online, d.mirrors == 0,
              let anchor = visible.first(where: { $0.vendor == 0x1234 }) else { return nil }
        return (d.x - anchor.x, d.y - anchor.y)
    }
}
func CGGetOnlineDisplayList(_ max: UInt32, _ list: UnsafeMutablePointer<UInt32>?, _ count: UnsafeMutablePointer<UInt32>?) -> CGError {
    if World.leavesAtRead > 0 { World.leavesAtRead -= 1; if World.leavesAtRead == 0 { World.unplug("G9") } }
    let online = World.displays.filter { $0.online }
    for (i, d) in online.enumerated() { list?[i] = d.id }
    count?.pointee = UInt32(online.count)
    return .success
}
func display(_ id: UInt32) -> Display? { World.index(id).map { World.displays[$0] } }
/// macOS can give no vendor for a display that is out of its list. The mirror can do that to the monitor.
func described(_ id: UInt32) -> Display? { display(id).flatMap { $0.online ? $0 : nil } }
func CGDisplayIsBuiltin(_ id: UInt32) -> Int32 { display(id)?.builtIn == true ? 1 : 0 }
func CGDisplayVendorNumber(_ id: UInt32) -> UInt32 { described(id)?.vendor ?? 0xFFFF_FFFF }
func CGDisplayModelNumber(_ id: UInt32) -> UInt32 { described(id)?.model ?? 0xFFFF_FFFF }
func CGDisplaySerialNumber(_ id: UInt32) -> UInt32 { described(id)?.serial ?? 0xFFFF_FFFF }
func CGDisplayScreenSize(_ id: UInt32) -> CGSize { CGSize(width: display(id)?.widthInMM ?? 0, height: 340) }
func CGDisplayMirrorsDisplay(_ id: UInt32) -> UInt32 { display(id)?.mirrors ?? 0 }
func CGDisplayBounds(_ id: UInt32) -> CGRect { World.bounds(id) }
func CGMainDisplayID() -> UInt32 { World.visible.first { $0.x == 0 && $0.y == 0 }?.id ?? 0 }
struct Mode { let width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, refreshRate: Double }
func DisplayMode(_ id: UInt32) -> Mode? {
    if let d = display(id), let own = d.modeWithoutMirror, d.mirrors == 0 { return Mode(width: own.0, height: own.1, pixelWidth: own.0, pixelHeight: own.1, refreshRate: d.rate) }
    return display(id).map { Mode(width: $0.width, height: $0.height, pixelWidth: $0.sizeOfOtherApp.map { 2 * $0.0 } ?? Int($0.native.width),
                             pixelHeight: $0.sizeOfOtherApp.map { 2 * $0.1 } ?? Int($0.native.height), refreshRate: $0.rate) }
}
func VDMDisplayIsCaptured(_ id: UInt32) -> Bool { display(id)?.captured == true }
func VDMNativePixelSize(_ id: UInt32, _ width: inout Int, _ height: inout Int) -> Bool {
    guard let d = display(id), d.online, d.hasNativeModes else { return false }
    width = Int(d.native.width); height = Int(d.native.height)
    return true
}
var newOrigins: [(id: UInt32, x: Int32, y: Int32)] = []
func CGBeginDisplayConfiguration(_ config: UnsafeMutablePointer<CGDisplayConfigRef?>) -> CGError {
    config.pointee = OpaquePointer(bitPattern: 1); newOrigins = []
    return .success
}
func CGConfigureDisplayOrigin(_ config: CGDisplayConfigRef?, _ id: UInt32, _ x: Int32, _ y: Int32) -> CGError {
    guard display(id) != nil else { return .illegalArgument }
    newOrigins.append((id, x, y))
    return .success
}
@discardableResult func CGCancelDisplayConfiguration(_ config: CGDisplayConfigRef?) -> CGError { newOrigins = []; return .success }
@discardableResult func CGCompleteDisplayConfiguration(_ config: CGDisplayConfigRef?, _ option: CGConfigureOption) -> CGError {
    if World.someCaptured { note("macOS", "the places are refused"); return .cannotComplete }
    World.placements += 1
    if World.displays.contains(where: { $0.sizeOfOtherApp != nil }) { World.placementsDuringOtherApp += 1 }
    if World.app?.screensAsleep == true { World.placementsAsleep += 1 }
    // The header of CoreGraphics: a place of its own takes a display out of its mirror.
    for new in newOrigins { let i = World.index(new.id)!; World.displays[i].x = Int(new.x); World.displays[i].y = Int(new.y); World.displays[i].mirrors = 0 }
    let shown = World.visible
    for (i, a) in shown.enumerated() { for b in shown[(i + 1)...] where a.frame.intersects(b.frame) { World.overlaps.append("\(a.name) and \(b.name)") } }
    World.notify("the app placed the displays")
    return .success
}
struct StandInForNSApp {
    func terminate(_ sender: Any?) {
        World.app?.applicationWillTerminate(Notification(name: Notification.Name("end")))
        World.endApp()
        World.notify("the displays after the end of the app")
    }
}
let NSApp = StandInForNSApp()
@available(macOS 14.0, *) struct StreamPresenter { static let shared = StreamPresenter(); var isHealthy = false }
final class VirtualDisplayManager {
    static let instance = VirtualDisplayManager()
    static func shared() -> VirtualDisplayManager { instance }
    var notchMenuBarEnabled = false, notchFailure: String?
    func resetAllMirroring() {
        if World.someCaptured { return }
        var changed = false
        for i in World.displays.indices where World.displays[i].mirrors != 0 {
            World.displays[i].mirrors = 0; World.displays[i].online = true; changed = true
        }
        if changed { World.inMirrorBefore[World.setOfDisplays] = nil; World.notify("the app ends the mirror") }
    }
    /// macOS remembers the new state for these displays.
    func stopMirroring(forDisplay id: UInt32) -> Bool {
        guard !World.someCaptured, let i = World.index(id), World.displays[i].mirrors != 0 else { return false }
        World.displays[i].mirrors = 0
        World.mirrorsEnded.append(World.displays[i].name); World.inMirrorBefore[World.setOfDisplays] = nil
        if World.displays[i].name == World.oldMirror && !World.displays.contains(where: { $0.vendor == 0x4C2D }) { World.oldMirror = nil }
        World.macOSLayout()
        World.notify("the app ends the mirror of \(World.displays[i].name)")
        return true
    }
    func destroyAllVirtualDisplays() { for d in World.displays where d.vendor == 0x1234 && d.name != "old virtual" { destroyVirtualDisplay(d.id) } }
    func destroyVirtualDisplay(_ id: UInt32) {
        guard World.virtualDisplaysEndAtOnce, World.index(id) != nil else { return }
        World.displays.removeAll { $0.id == id }
        for i in World.displays.indices where World.displays[i].mirrors == id { World.displays[i].mirrors = 0; World.displays[i].online = true }
        World.placeholder(); World.macOSLayout()
        World.notify("the virtual display is gone")
    }
    func createVirtualDisplay(withWidth width: UInt32, height: UInt32, ppi: UInt32, hiDPI: Bool, name: String,
                              refreshRate: Double, matchingDisplay: UInt32) -> UInt32 {
        World.creations += 1
        quietly { destroyAllVirtualDisplays() }     // the real function also starts with that
        if World.creationFailures > 0 || (World.creationFailsWithOldOne && World.named("old virtual") != nil) {
            World.creationFailures = max(0, World.creationFailures - 1)
            note("macOS", "no virtual display")
            return 0
        }
        World.dropOut(after: 0.5, for: World.creationTakesMonitorAway)
        World.nextVirtualID += 1
        World.displays.append(Display(id: World.nextVirtualID, name: "virtual", vendor: 0x1234, model: 0x5678, serial: 0x4731,
                                      width: Int(width) / (hiDPI ? 2 : 1), height: Int(height) / (hiDPI ? 2 : 1), native: CGSize(width: Int(width), height: Int(height)), rate: refreshRate))
        World.placeholder(); World.mirrorAgain(World.nextVirtualID); World.macOSLayout()
        World.notify("+ virtual display \(World.nextVirtualID)")
        return World.nextVirtualID
    }
    func mirrorDisplay(_ source: UInt32, toDisplay target: UInt32, atRate: Double) -> Bool {
        guard let t = World.index(target), World.displays[t].online, World.index(source) != nil else { return false }
        let name = World.displays[t].name
        World.mirrorAttempts += 1
        if World.mirrorFails.contains(name) || World.mirrorFailures > 0 || World.someCaptured {
            World.mirrorFailures = max(0, World.mirrorFailures - 1)
            note("macOS", "the mirror to \(name) fails")
            World.dropOut(after: 0.3, for: World.failureTakesMonitorAway)
            if World.refusalsAreChanges && World.mirrorAttempts < 400 { World.notifyMirror("the mode of \(name) was changed and changed back") }   // an end also for code that never makes a pause
            return false
        }
        if World.heldOutOfMirror.contains(name) { note("macOS", "a mirror to \(name) is accepted, and nothing changes"); return true }
        World.displays[t].mirrors = source; World.inMirrorBefore[World.setOfDisplays] = name
        if World.leavesListInCall && World.displays[t].deepMirror { World.displays[t].online = false }
        World.mirrorCalls.append((Clock.now, name))
        World.notifyMirror("\(name) mirrors the virtual display")
        if World.mirrorLasts > 0 {
            let call = World.mirrorCalls.count
            Clock.after(World.mirrorLasts, process: 0) {
                guard World.mirrorCalls.count == call, World.named(name)?.mirrors == source else { return }
                World.change(name) { $0.mirrors = 0 }
                World.macOSLayout()
                if World.mirrorEndIsTold { World.notify("the mirror ends") } else { note("macOS", "the mirror ends, and nobody is told") }
            }
        }
        if display(target)?.deepMirror == true {
            Clock.after(3, process: 0) {
                guard let i = World.index(target), World.displays[i].mirrors == source, World.displays[i].online else { return }
                World.displays[i].online = false
                World.notify("\(name) leaves the display list, it still mirrors")
            }
        }
        return true
    }
    func setPanelMode(_ id: UInt32, pointWidth: Int, pointHeight: Int, pixelWidth: Int, pixelHeight: Int, atRate: Double) -> Bool {
        guard let d = display(id), d.online else { return false }
        World.panelModes.append(d.name)
        return true
    }
    func displayHasAdaptiveSync(_ id: UInt32) -> Bool { display(id)?.deepMirror ?? false }
    func reassertFixedMode(onDisplay: UInt32, atRate: Double) -> Bool { true }
    func displaySupportsHDR(_ id: UInt32) -> Bool { false }
    func isHDREnabled(forDisplay: UInt32) -> Bool { false }
    func setHDREnabled(_ on: Bool, forDisplay: UInt32) -> Bool { false }
}

final class App {
    var setupGeneration = 0, currentVirtualID: UInt32 = 0, targetExternalDisplayID: UInt32 = 0
    var isActive = false, isRestarting = false, isSettingUp = false, wasDisconnected = false
    var disconnectConfirmationPending = false, screensAsleep = false
    var currentPresetName = "", lastDisplayCount: UInt32 = 0, lastRealMonitorID: UInt32 = 0
    var boundPanelHasAdaptiveSync = false, boundPanelPinRate = 0.0, boundPanelNativeWidth = 0, boundPanelNativeHeight = 0
    var saveArrangementTimer: Timer?, suppressArrangementSaveUntil: Date = .distantPast
    var arrangementRestorePending = false, arrangementRestoreRequests = 0, arrangementWaitLogged = false
    var mirroredPanelHasVirtualSize = false, lastArrangementKey: String?, monitorWasAway = false, looksWithoutMirror = 0, attachTimes: [Date] = []
    var virtualDisplayConfig: PresetConfig?, virtualModeFixTimes: [Date] = []
    var secondCopyMessageIsOpen = false, panelOwnModeNote: (UInt32, Int, Int, Int, String)?
    var presetWaits = false, looksWithoutMonitor = 0, failedSetups = 0, setupDropouts = 0, needsNewConnection = false, newConnections = 0, monitorMissingSince: Date?
    var orphanStays = false, seenBack = false, disconnectConfirmations = 0
    typealias MonitorIdentity = (vendor: Int, model: Int, serial: Int)
    var savedBeforeChoice: (generation: Int, monitor: MonitorIdentity?)?, unnamedAtLastLook: Set<UInt32> = [], othersAtLastLook: Set<UInt32> = [], displayOfSetup: UInt32 = 0
    var presetWaitsForOtherApp = false, pickedMonitor: UInt32?, mirrorRefusals: [Date] = []      // in 1.3.1
    // The parts that this test does not look at.
    var streamActive = false, streamFallbackPending = false, streamSavedPanelMode: Int?
    func streamWanted() -> Bool { false }
    func beginStream(virtualID: UInt32, externalID: UInt32, rate: Double, generation: Int, completion: @escaping (Bool) -> Void) {}
    func stopStream(restorePanel: Bool) { streamActive = false }
    func scheduleStreamFallbackLook() {}
    func placePanelAtFarCorner(virtualID: UInt32, externalID: UInt32) {}
    struct MonitorMenu { func logSnapshot(_ log: (String) -> Void) {} }
    let monitorMenu = MonitorMenu()
    func rebuildMenu() {}
    // When the monitor shows a desktop of its own, the real function finds a scale of 1 there and looks again after 2 s.
    func verifyBackingScale(externalID: UInt32, config: PresetConfig) {
        guard isActive, currentVirtualID != 0, display(externalID)?.online == true, CGDisplayMirrorsDisplay(externalID) != currentVirtualID else { return }
        let virtualID = currentVirtualID, generation = setupGeneration
        Clock.after(2, process: Clock.process) { [weak self] in self?.handleDroppedMirror(externalID: externalID, virtualID: virtualID, config: config, generation: generation) }
    }
    func presetUsesPanelOwnMode(_ config: PresetConfig, panel: UInt32) -> Bool { config.logicalWidth == 3840 && config.logicalHeight == 1080 }
    func getDisplayRefreshRate(_ id: UInt32) -> Double { display(id).map { $0.hasNativeModes ? $0.rate : 60 } ?? 60 }   // 60 without a list, as in the app
    func nativeRefreshRates(_ id: UInt32, includingVRR: Bool = false) -> [Double] { display(id).map { $0.hasNativeModes ? $0.nativeRates ?? [$0.rate] : [] } ?? [] }
    func nativePixelSize(_ id: UInt32) -> CGSize? { display(id).flatMap { $0.online && $0.hasNativeModes ? $0.native : nil } }
    @discardableResult func logPanelModeSummary(_ id: UInt32) -> CGSize? { nativePixelSize(id) }
    func stopDisplayChangeMonitoring() {}
    var quitsFromMenu = false
    func removeMenuBarIcon() { note("app", "the menu bar icon is gone") }
    func startDisplayChangeMonitoring() { periodic() }
    private func periodic() {
        Clock.after(30, process: Clock.process) { [weak self] in self?.periodicDisplayCheck(); self?.periodic() }
    }
    // Another app can set a small mode on the virtual display. The real function puts the mode back.
    @discardableResult func ensureVirtualDisplayMode() -> Bool {
        guard World.modeCorrectionWorks, let config = virtualDisplayConfig, let i = World.index(currentVirtualID), !World.someCaptured,
              World.displays[i].width != Int(config.logicalWidth) else { return true }
        World.displays[i].width = Int(config.logicalWidth); World.displays[i].height = Int(config.logicalHeight)
        World.notify("the app puts the mode of the virtual display back")
        return true
    }
    static var cleanupMarker = false
    func isCleanupRestart() -> Bool { defer { App.cleanupMarker = false }; return App.cleanupMarker }
    func markCleanupRestart() { App.cleanupMarker = true }
    // The end of the process. The helper or launchd starts the app again after some seconds.
    func relaunchApp(planned: Bool = true) {
        startOfRelaunch(planned: planned)
        disableHiDPIForDisconnect()
        World.endApp()
        World.notify("the displays after the end of the app")
        Clock.after(6, process: 0) { World.startApp() }
    }
