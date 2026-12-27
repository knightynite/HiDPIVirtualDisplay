// The cases. Each one starts with a preset that the user applied, and with displays
// that the user arranged. Times are in seconds.
let G9 = Display(id: 1, name: "G9", vendor: 0x4C2D, model: 0x7476, serial: 777, width: 3840, height: 1080,
                 native: CGSize(width: 7680, height: 2160), rate: 120, widthInMM: 1400)
let DELL = Display(id: 2, name: "Dell", vendor: 0x10AC, model: 0x4000, serial: 555)
let LG = Display(id: 3, name: "LG", vendor: 0x1E6D, model: 0x5000, serial: 556, width: 1920, height: 1080)
let LAPTOP = Display(id: 9, name: "laptop", vendor: 0x0610, model: 0xA05F, serial: 99, width: 1728, height: 1117, widthInMM: 340, builtIn: true)
let preset = "g9-57-5120x1440", otherPreset = "g9-57-4389x1234", dellPreset = "4k-2560x1440", ownPreset = "g9-57-3840x1080"
typealias Places = [String: (Int, Int)]

var macOSBehaviour: () -> Void = {}
var only: String?, failures = 0, checks = 0, title = ""
func fail(_ what: String) { failures += 1; print("FAIL \(title): \(what)") }
func expect(_ ok: Bool, _ what: @autoclosure () -> String) { checks += 1; if !ok { fail(what()) } }
func text(_ places: Places) -> String { places.keys.sorted().map { "\($0) \(places[$0]!)" }.joined(separator: ", ") }

/// The G9 has the mirror, every other display is where the user put it, and so is the main display.
func expectSetup(_ when: String, _ places: Places = [:], main: String? = nil, mirror: [String] = ["G9"]) {
    expect(World.mirrored == mirror && World.app?.isActive == true, "\(when): the mirror is on \(World.mirrored), the preset is \(World.app?.isActive == true ? "on" : "off")")
    expect(World.app?.waitsForOtherApp() == false && World.app?.savedPresetIsOff() == false, "\(when): the menu says that the preset waits")
    for (name, place) in places.sorted(by: { $0.key < $1.key }) where World.named(name) != nil {
        let now = World.place(name)
        expect(now != nil && now! == place, "\(when): \(name) is at \(now.map { "\($0)" } ?? "no place"), the user had it at \(place)")
    }
    if let main = main { expect(World.main == (main == "G9" ? "virtual" : main), "\(when): the main display is \(World.main), the user had \(main)") }
}
func expectIdle(_ when: String) {
    expect(World.mirrored.isEmpty && World.app?.isActive == false, "\(when): the mirror is on \(World.mirrored), the preset is \(World.app?.isActive == true ? "on" : "off")")
    expect(!World.displays.contains { $0.vendor == 0x1234 }, "\(when): a virtual display is there that no monitor shows")
}
/// Seconds from `start` until the G9 got its mirror.
func expectMirror(after start: Double, within limit: Double) {
    let first = World.mirrorCalls.first { $0.time >= start && $0.name == "G9" }
    expect(first != nil && first!.time - start <= limit, "the mirror came after \(first.map { String(format: "%.1f s", $0.time - start) } ?? "never"), the limit is \(limit) s")
}
func scenario(_ name: String, wrongMonitorAllowed: Bool = false, _ body: () -> Void) {
    if let only = only, !name.hasPrefix(only) { return }
    title = name
    if showLog { print("=== \(name)") }
    World.reset()
    macOSBehaviour()
    UserDefaults.standard.values = [:]
    App.cleanupMarker = false
    body()
    if !wrongMonitorAllowed {
        let wrong = World.mirrorCalls.filter { $0.name != "G9" }
        expect(wrong.isEmpty, "the app put the mirror on \(Set(wrong.map { $0.name }).sorted())")
    }
    if let window = World.window { expect(Clock.now - World.windowOpened < 10, "the small window is still there: \(window)") }
    expect(World.placementsDuringOtherApp == 0, "the app placed displays \(World.placementsDuringOtherApp) times while another app held the monitor")
    expect(World.placementsAsleep == 0, "the app placed displays \(World.placementsAsleep) times while the screens were asleep")
    expect(World.overlaps.isEmpty, "the app put displays on top of each other: \(World.overlaps.first ?? "")")
}
func start(_ displays: [Display], _ places: Places = [:], main: String = "G9", keepMain: Bool = false, bound: Display? = G9, launch: Bool = true) {
    let settings = UserDefaults.standard
    settings.set(preset, forKey: "lastActivePreset")
    settings.set(true, forKey: "wasRunningWhenCrashed")
    settings.set(true, forKey: "autoRestoreOnCrash")
    settings.set(true, forKey: "autoApplyOnConnect")
    settings.set(keepMain, forKey: "keepExternalAsMainDisplay")
    if let monitor = bound {
        settings.set(Int(monitor.vendor), forKey: "boundMonitorVendor")
        settings.set(Int(monitor.model), forKey: "boundMonitorModel")
        settings.set(Int(monitor.serial), forKey: "boundMonitorSerial")
    }
    World.displays = displays
    World.macOSLayout()
    guard launch else { return }
    World.startApp()
    Clock.run(40)
    if !places.isEmpty { World.arrange(places, main: main); Clock.run(20) }
}
func after(_ seconds: Double) { Clock.run(seconds) }
func quietly(_ body: () -> Void) { let n = World.notifications; World.notifications = []; body(); World.notifications = n }
func choose(_ name: String) { World.app!.applyPreset(NSMenuItem(representedObject: name)) }
func screensSleep() { note("macOS", "the screens sleep"); World.app?.screensAsleep = true }
func screensWake() { note("macOS", "the screens wake"); wakeScreens() }
/// In the log of a Mac with a G9, the note of the screens came first, in the same second or one second before (3 of 3 wakes).
func macWakes() { screensWake(); after(0.4); note("macOS", "the Mac wakes"); World.app?.handleWakeFromSleep() }
func moved(_ d: Display, id: UInt32? = nil, vendor: UInt32? = nil, model: UInt32? = nil, serial: UInt32? = nil) -> Display {
    Display(id: id ?? d.id, name: d.name, vendor: vendor ?? d.vendor, model: model ?? d.model, serial: serial ?? d.serial, width: d.width, height: d.height,
            native: d.native, rate: d.rate, widthInMM: d.widthInMM, builtIn: d.builtIn, deepMirror: d.deepMirror)
}
let below: Places = ["laptop": (600, 1440)], left: Places = ["laptop": (600, 1440), "Dell": (-2560, 300)]
let settings = UserDefaults.standard
/// The G9 in the seconds before macOS has read its identity.
let unread = moved(G9, vendor: 0x756E6B6E, model: 0x717, serial: 0)
func readIdentity() { World.change("G9") { $0.vendor = G9.vendor; $0.model = G9.model; $0.serial = G9.serial }; World.notify("macOS has the identity of the G9") }
/// The virtual display of an app that ended while the displays slept. macOS removes it after the wake (measured on macOS 27.2.1).
let oldVirtual = Display(id: 90, name: "old virtual", vendor: 0x1234, model: 0x5678, serial: 0x4731)
func savedMonitor() -> Int { settings.integer(forKey: "boundMonitorSerial") }
func expectRow() { expect(World.app?.savedPresetIsOff() == true, "the menu has no row to switch HiDPI off") }
func toggleAutoApply() { World.app!.toggleAutoApply(NSMenuItem(representedObject: nil)) }
func expectG9Saved() { expect(savedMonitor() == 777, "the saved monitor has the serial number \(savedMonitor())") }
/// The app runs, and the user has not picked a preset yet, or has switched HiDPI off.
func startIdle(_ displays: [Display], saved: Display?) { start(displays, bound: saved, launch: false); settings.set(nil, forKey: "lastActivePreset"); World.startApp(); after(10); expectIdle("before") }
func endTheApp() { World.app!.applicationWillTerminate(Notification(name: Notification.Name("end"))); World.endApp(); after(5) }
func crash() { note("macOS", "a crash"); World.endApp(); after(3); World.startApp() }
/// Runs until the app writes this text to its log.
func waitFor(_ text: String) {
    var seen = logLines.count
    for _ in 0..<1200 { after(0.1); if logLines[seen...].contains(where: { $0.contains(text) }) { return }; seen = logLines.count }
    fail("not in the log: \(text)")
}
func waitForTheVirtualDisplay() { for _ in 0..<900 where World.app?.currentVirtualID ?? 0 == 0 { after(0.1) }; after(1) }

func monitorCases() {
    // An older version put the mirror on the second monitor while the G9 was away. macOS does it again by itself.
    for (second, others) in [("Dell", [LAPTOP, DELL]), ("Dell", [DELL]), ("LG", [DELL, LG])] as [(String, [Display])] {
        let there = others.map { $0.name }.joined(separator: " and "), places: Places = others.count == 1 ? ["Dell": (-2560, 300)] : others[0].builtIn ? left : ["Dell": (-2560, 300), "LG": (5120, 0)]
        for away in [3.0, 9] { scenario("old mirror on the \(second), with \(there): the G9 away \(Int(away)) s, two times") { start(others + [G9], places); World.oldMirror = second
            for round in 1...2 { World.unplug("G9"); after(1.5); expect(World.mirrored.isEmpty, "time \(round): the mirror is on \(World.mirrored)"); after(away - 1.5); World.plug(G9, mirrorBack: true); after(60)
                expectSetup("back, time \(round)", places) }
            expect(World.mirrorsEnded == [second], "the app ended the mirrors of \(World.mirrorsEnded)") } }
        scenario("old mirror on the \(second), with \(there): the Mac wakes, and the G9 comes 8 s later") { start(others + [G9], places); World.oldMirror = second; screensSleep(); after(5); World.unplug("G9"); after(600)
            expect(World.mirrorsEnded.isEmpty, "the app changed the displays while they were asleep"); macWakes(); after(4); expect(World.mirrored.isEmpty, "4 s after the wake: the mirror is on \(World.mirrored)"); after(4)
            World.plug(G9); after(60); expectSetup("awake", places) }
    }
    scenario("old mirror on the Dell: another app has captured the laptop") { start([LAPTOP, DELL, G9], left); World.oldMirror = "Dell"; World.change("laptop") { $0.captured = true }; World.unplug("G9"); after(5)
        expect(World.mirrorsEnded.isEmpty, "a mirror ended in a capture"); World.plug(G9, mirrorBack: true); after(60); World.change("laptop") { $0.captured = false }; after(60); expectSetup("after the other app", left) }
    scenario("the G9 is back in the mirror, and macOS reads its identity 5 s later") { start([LAPTOP, G9], below); World.unplug("G9"); after(2)
        World.plug(moved(G9, id: 7, vendor: 0x756E6B6E, model: 0x717, serial: 0), mirrorBack: true); after(5); expect(World.mirrored == ["G9"] && World.mirrorsEnded.isEmpty, "the app took the G9 out of the mirror")
        readIdentity(); after(60); expectSetup("back", below) }
    scenario("the user mirrors on the Dell too: the app leaves it") { start([LAPTOP, DELL, G9], below); let v = World.named("virtual")!.id; World.change("Dell") { $0.mirrors = v }; World.macOSLayout(); World.notify("the user"); after(120)
        expect(World.mirrored == ["Dell", "G9"] && World.mirrorsEnded.isEmpty, "the mirror is on \(World.mirrored)") }
    // The G9 is the only external monitor.
    scenario("one monitor: away 60 s") { start([LAPTOP, G9], below); World.unplug("G9"); after(60); expectIdle("away"); let t = Clock.now
        World.plug(G9); after(60); expectSetup("back", below); expectMirror(after: t, within: 12) }
    scenario("one monitor: away 60 s, back while the app starts") { start([LAPTOP, G9]); World.unplug("G9"); after(13.5)
        quietly { World.plug(G9) }; let t = Clock.now; after(60); expectSetup("back"); expectMirror(after: t, within: 20) }
    scenario("one monitor: the app starts first") { start([LAPTOP], launch: false); World.startApp(); after(20); let t = Clock.now
        World.plug(G9); after(60); expectSetup("connected"); expectMirror(after: t, within: 12) }
    scenario("one monitor: 6 s after the wake") { start([LAPTOP, G9], below); screensSleep(); World.unplug("G9"); after(600); macWakes(); after(6)
        World.plug(G9); after(60); expectSetup("awake", below) }
    scenario("one monitor: away 6 s in the wait before the mirror") { start([LAPTOP, G9], launch: false); World.startApp(); after(4.5)
        World.unplug("G9"); after(6); World.plug(G9); after(90); expectSetup("back") }
    scenario("one monitor: the Mac wakes without it") { start([LAPTOP, G9], below); screensSleep(); after(5); quietly { World.unplug("G9") }; after(1); macWakes(); after(600)
        expectIdle("awake"); World.plug(G9); after(60); expectSetup("back", below) }
    for away in [1.0, 3, 5, 8, 11, 15, 30] { for later in stride(from: 0.5, through: 8, by: 0.5) {
        scenario("one monitor: back after 60 s, and \(later) s later away again for \(away) s") { start([LAPTOP, G9], below); World.unplug("G9"); after(60)
            World.plug(G9); after(later); World.unplug("G9"); after(away); World.plug(G9); after(120); expectSetup("back", below) }
    } }
    scenario("one monitor: the mirror fails once after a dropout") { start([LAPTOP, G9], below, main: "laptop"); World.unplug("G9"); after(3); World.mirrorFailures = 1
        World.plug(G9); after(60); expectSetup("back", below, main: "laptop") }
    scenario("one monitor: the mirror ends and never works again, the G9 away 3 s") { start([LAPTOP, G9], below); World.mirrorFails = ["G9"]; World.unplug("G9"); after(3); World.plug(G9)
        after(3600); expect(World.mirrorAttempts <= 7, "\(World.mirrorAttempts) attempts"); expect(World.mirrored.isEmpty && World.app?.isActive == false, "the preset is still on") }
    scenario("one monitor: macOS refuses the mirror for an hour, no dropout and no display change") { start([LAPTOP, G9], below); let id = World.app!.currentVirtualID, before = World.mirrorAttempts
        World.mirrorFails = ["G9"]; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout(); World.notify("the mirror ends"); after(3600)
        expect(World.mirrorAttempts - before <= 20, "\(World.mirrorAttempts - before) attempts"); World.mirrorFails = []; after(270); expectSetup("later", below); expect(World.app!.currentVirtualID == id, "a new virtual display") }
    scenario("one monitor: macOS refuses the mirror for 10 minutes, and each attempt is a display change") { start([LAPTOP, G9], below, main: "laptop"); let id = World.app!.currentVirtualID, before = World.mirrorAttempts
        World.mirrorFails = ["G9"]; World.refusalsAreChanges = true; World.change("G9") { $0.mirrors = 0; $0.sizeOfOtherApp = (3840, 1080) }; World.macOSLayout(); World.notify("the game starts"); after(630)
        expect(World.mirrorAttempts - before <= 30, "\(World.mirrorAttempts - before) attempts"); World.mirrorFails = []; World.change("G9") { $0.sizeOfOtherApp = nil }; let end = Clock.now; World.notify("the game ends")
        after(60); expectMirror(after: end, within: 2); expectSetup("after the game", below, main: "laptop"); expect(World.app!.currentVirtualID == id, "a new virtual display") }
    // A game that captures the monitor. macOS refuses the mirror until the game ends, also for a new virtual display.
    for size in [nil, (3840, 1080)] as [(Int, Int)?] { for seconds in [30.0, 100, 3600] {
        for how in ["", ", after 2 s without the monitor", ", after 9 s without the monitor", ", the Mac sleeps and wakes in that time", ", the virtual display goes away"] {
            scenario("a game captures the monitor\(size == nil ? "" : " with another size") for \(Int(seconds)) s\(how)") { start([LAPTOP, G9], below, main: "laptop"); let id = World.app!.currentVirtualID
                if how.hasPrefix(", after") { World.unplug("G9"); after(how.contains(" 2 s") ? 2 : 9); World.plug(G9) }
                World.change("G9") { $0.mirrors = 0; $0.captured = true; $0.sizeOfOtherApp = size }; World.macOSLayout(); World.notify("the game starts")
                if how.contains("sleeps") { after(10); screensSleep(); after(60); macWakes() }
                if how.contains("goes away") { after(5); World.displays.removeAll { $0.id == id }; World.notify("the virtual display goes away") }
                after(seconds); World.change("G9") { $0.captured = false; $0.sizeOfOtherApp = nil }; World.notify("the game ends"); after(60)
                expectSetup("after the game", below, main: "laptop"); if !how.contains("goes away") { expect(World.app!.currentVirtualID == id, "a new virtual display") } } } } }
    // The game had the monitor from its return on, and did not change the mirror or the mode. Then its end is no display change (measured on macOS 27.2).
    for seconds in [20.0, 100, 700, 3600] { for away in [2.0, 9] {
        scenario("a game captures the monitor at its return after \(Int(away)) s, for \(Int(seconds)) s, and its end is no display change") { start([LAPTOP, G9], below, main: "laptop"); let id = World.app!.currentVirtualID
            World.unplug("G9"); after(away); quietly { World.plug(G9); World.change("G9") { $0.captured = true } }; World.notify("+ G9, and the game has it"); after(seconds)
            let attempts = World.mirrorAttempts; World.change("G9") { $0.captured = false }; after(45); expect(World.mirrorAttempts > attempts, "no attempt in 45 s after the game")
            expectSetup("after the game", below, main: "laptop"); expect(World.app!.currentVirtualID == id, "a new virtual display") } } }
    // The preset is off when the game starts, or goes off in that time. It must come back after the game.
    for seconds in [30.0, 100, 3600] {
        for how in ["the app starts", "the app starts, and the Mac sleeps and wakes", "the G9 leaves for 40 s", "the user picks another preset", "the user picks the same preset"] {
            scenario("a game captures the monitor for \(Int(seconds)) s, and \(how) in that time") { start([LAPTOP, G9], below, main: "laptop"); let other = how.contains("another preset")
                func game(_ on: Bool) { World.change("G9") { $0.captured = on; if on { $0.mirrors = 0 } }; World.macOSLayout(); World.notify("the game \(on ? "starts" : "ends")") }
                if how.hasPrefix("the app starts") { World.app!.applicationWillTerminate(Notification(name: Notification.Name("end"))); World.endApp(); after(5); World.change("G9") { $0.captured = true }; World.startApp(); after(10) } else { game(true); after(10) }
                if how.contains("sleeps") { screensSleep(); after(60); macWakes() }
                if how.contains("leaves") { World.unplug("G9"); after(40); World.plug(G9); World.change("G9") { $0.captured = true }; after(1) }
                if how.contains("picks") { choose(other ? otherPreset : preset); after(10) }
                let attempts = World.mirrorAttempts; after(seconds); expect(World.mirrorAttempts - attempts <= 3 + Int(seconds / 200), "\(World.mirrorAttempts - attempts) attempts in \(Int(seconds)) s"); game(false); after(60)
                if other { expectSetup("after the game") } else { expectSetup("after the game", below, main: "laptop") }
                expect(UserDefaults.standard.string(forKey: "lastActivePreset") == (other ? otherPreset : preset), "the saved preset is \(UserDefaults.standard.string(forKey: "lastActivePreset") ?? "gone")") } } }
    scenario("a game captures the monitor, the user picks a preset in that time, and macOS refuses 2 mirrors after the game") { start([LAPTOP, G9], below, main: "laptop")
        World.change("G9") { $0.captured = true; $0.mirrors = 0 }; World.notify("the game starts"); after(5); choose(preset); after(30); World.mirrorFailures = 2
        World.change("G9") { $0.captured = false }; World.notify("the game ends"); after(60); expectSetup("after the game", below, main: "laptop") }
    // A game on another display, for example the screen of a MacBook, or on the virtual display. macOS refuses the mirror then too (measured on macOS 27.2.1).
    // The end of a capture alone is no display change.
    func savedPreset() -> String { UserDefaults.standard.string(forKey: "lastActivePreset") ?? "gone" }
    for who in ["laptop", "virtual"] { for seconds in [30.0, 100, 700] {
        for how in ["the G9 leaves for 5 s", "the G9 leaves for 5 s and macOS puts the mirror back", "the Mac sleeps and wakes, and the mirror is gone", "the G9 leaves for 40 s", "the virtual display goes away", "the app starts", "the user picks another preset", "the user picks the same preset"] {
            let sameOne = ["leaves for 5 s", "sleeps"].contains { how.contains($0) }; if who == "virtual" && !sameOne { continue }      // without the virtual display there is no capture
            scenario("a game captures the \(who) display for \(Int(seconds)) s, \(how) in that time") { start([LAPTOP, G9], below, main: "laptop"); let id = World.app!.currentVirtualID, other = how.contains("another preset")
                if how == "the app starts" { endTheApp() }; World.change(who) { $0.captured = true }; if how == "the app starts" { World.startApp() }; after(5)
                if how.contains("leaves") { World.unplug("G9"); after(how.contains(" 5 s") ? 5 : 40); World.plug(G9, mirrorBack: how.contains("puts")) }
                if how.contains("sleeps") { screensSleep(); after(60); World.change("G9") { $0.mirrors = 0 }; macWakes() }
                if how.contains("goes away") { World.displays.removeAll { $0.id == id }; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout(); World.notify("the virtual display goes away") }
                if how.contains("picks") { choose(other ? otherPreset : preset) }
                after(seconds); expect(World.app!.waitsForOtherApp() == (World.mirrored != ["G9"]), "in the game: the mirror is on \(World.mirrored), and the menu says \(World.app!.waitsForOtherApp() ? "" : "not ")that the preset waits")
                World.change(who) { $0.captured = false }; after(60)
                if other { expectSetup("after the game") } else { expectSetup("after the game", below, main: "laptop") }
                if sameOne { expect(World.app!.currentVirtualID == id, "a new virtual display") }; expect(savedPreset() == (other ? otherPreset : preset), "the saved preset is \(savedPreset())") } } } }
    for who in ["G9", "laptop"] { for seconds in [3.0, 30, 100, 700] { for how in ["the app starts", "the app starts, and the Mac sleeps and wakes", "the user picks another preset", "the user switches HiDPI off", "the G9 leaves for good"] {
        scenario("a game captures the \(who) display for \(Int(seconds)) s, \(how) in that time, and Auto-Apply on Reconnect is off") { start([LAPTOP, G9], below, main: "laptop"); UserDefaults.standard.set(false, forKey: "autoApplyOnConnect")
            endTheApp(); World.change(who) { $0.captured = true }; World.startApp(); after(2.5); let other = how.contains("another preset")
            if how.contains("sleeps") { screensSleep(); after(60); macWakes() }; if how.contains("picks") { choose(otherPreset) }; if how.contains("off") { World.app!.disableHiDPIAction() }; if how.contains("good") { World.unplug("G9") }
            after(seconds); World.change(who) { $0.captured = false }; after(75)
            if how.contains("off") || how.contains("good") { expectIdle("after the game") } else if other { expectSetup("after the game") } else { expectSetup("after the game", below, main: "laptop") }
            expect(savedPreset() == (how.contains("off") ? "gone" : other ? otherPreset : preset), "the saved preset is \(savedPreset())") } } } }
    // With Auto-Apply off, only the 30-second look brings the preset back. A dark monitor can leave the display list, and it can miss a look.
    for auto in [true, false] { for back in [1.0, 5, 15] { for begin in [5.0, 15, 25] {
        scenario("a game captures the laptop, the app starts, the screens sleep \(begin) s later without the G9, it is back \(back) s after the wake, Auto-Apply is \(auto ? "on" : "off")") { start([LAPTOP, G9], below, main: "laptop"); UserDefaults.standard.set(auto, forKey: "autoApplyOnConnect")
            endTheApp(); World.change("laptop") { $0.captured = true }; World.startApp(); after(begin); screensSleep(); after(2); World.unplug("G9"); after(38); screensWake(); after(back); World.plug(G9); after(60)
            World.change("laptop") { $0.captured = false }; after(75); expectSetup("after the game", below, main: "laptop") } } } }
    for begin in stride(from: 26.0, through: 34, by: 1) {
        scenario("a game captures the laptop, the app starts, the G9 is away for 5 s \(Int(begin)) s later, and Auto-Apply is off") { start([LAPTOP, G9], below, main: "laptop"); UserDefaults.standard.set(false, forKey: "autoApplyOnConnect")
            endTheApp(); World.change("laptop") { $0.captured = true }; World.startApp(); after(begin); World.unplug("G9"); after(5); World.plug(G9); after(60); World.change("laptop") { $0.captured = false }; after(75); expectSetup("after the game", below, main: "laptop") } }
    for away in [100.0, 3600] { scenario("a game captures the laptop, the app starts, then the G9 is away for \(Int(away)) s, and Auto-Apply is off") { start([LAPTOP, G9], below, main: "laptop"); UserDefaults.standard.set(false, forKey: "autoApplyOnConnect")
        endTheApp(); World.change("laptop") { $0.captured = true }; World.startApp(); after(10); World.unplug("G9"); after(away); World.plug(G9); after(60); World.change("laptop") { $0.captured = false }; after(75); expectIdle("after the game") } }
    for dell in [false, true] { for back in [0.0, 2, 5, 9] { scenario("a game captures the laptop, the app starts, the Mac sleeps and wakes, \(dell ? "the Dell is there, " : "")the G9 is back \(Int(back)) s after the wake, and Auto-Apply is off") {
        start(dell ? [LAPTOP, DELL, G9] : [LAPTOP, G9]); UserDefaults.standard.set(false, forKey: "autoApplyOnConnect"); endTheApp(); World.change("laptop") { $0.captured = true }; World.startApp(); after(10)
        screensSleep(); World.unplug("G9"); after(60); macWakes(); after(back); World.plug(G9); after(60); World.change("laptop") { $0.captured = false }; after(75); expectSetup("after the game") } } }
    scenario("a game captures the laptop, the app starts, and the user switches Auto-Apply off in that time") { start([LAPTOP, G9], below, main: "laptop")
        endTheApp(); World.change("laptop") { $0.captured = true }; World.startApp(); after(40); UserDefaults.standard.set(false, forKey: "autoApplyOnConnect"); after(60); World.change("laptop") { $0.captured = false }; after(75); expectSetup("after the game", below, main: "laptop") }
    scenario("a game captures the laptop, the app starts, and the user picks Disable HiDPI in that time") { start([LAPTOP, G9]); endTheApp(); World.change("laptop") { $0.captured = true }; World.startApp(); after(40)
        expect(World.app!.waitsForOtherApp(), "the menu does not say that the preset waits"); World.app!.disableHiDPIAction(); after(5); expect(World.app?.waitsForOtherApp() == false, "the menu says that the preset waits"); after(60); World.change("laptop") { $0.captured = false }; after(75); expectIdle("after the game") }
    // Assumed: the monitor can show up with the same number and without its identity ("unkn"). That must not become the saved monitor.
    for auto in [true, false] { scenario("a game captures the laptop in a setup, the G9 has no identity at the end of the setup, Auto-Apply is \(auto ? "on" : "off")") {
        start([LAPTOP, G9]); UserDefaults.standard.set(auto, forKey: "autoApplyOnConnect"); endTheApp(); World.startApp(); for _ in 0..<200 where World.named("virtual") == nil { after(0.1) }
        World.change("laptop") { $0.captured = true }; after(2.5); World.change("G9") { $0.vendor = 0x756E6B6E; $0.model = 0; $0.serial = 0; $0.native = CGSize(width: 1920, height: 1080) }; after(3)
        World.change("G9") { $0.vendor = G9.vendor; $0.model = G9.model; $0.serial = G9.serial; $0.native = G9.native }; World.notify("the G9 has its identity again"); after(40)
        World.change("laptop") { $0.captured = false }; after(75); expectSetup("after the game") } }
    // The end of a capture is no display change, so the places of the user must be saved without one.
    for gap in [0.5, 1, 1.4, 3] { for seconds in [20.0, 100] { scenario("the user moves the laptop screen, \(gap) s later a program captures the Dell for \(Int(seconds)) s, and later the G9 is away for 60 s") {
        start([LAPTOP, DELL, G9], ["laptop": (600, 1440), "Dell": (-2560, 300)], main: "laptop"); let new: Places = ["laptop": (1000, 1440), "Dell": (-2560, 300)]
        World.arrange(new, main: "laptop"); after(gap); World.change("Dell") { $0.captured = true }; after(seconds); World.change("Dell") { $0.captured = false }; after(60)
        World.unplug("G9"); after(60); World.plug(G9); after(60); expectSetup("later", new, main: "laptop") } } }
    // The saved monitor is the G9, and the user picks a preset for another monitor in the game. That one gets it after the game, and the G9 does not get it later.
    for auto in [true, false] { for seconds in [10.0, 100] { scenario("a game captures the laptop, the user picks a preset for the Dell in that time, after \(Int(seconds)) s the game ends, Auto-Apply is \(auto ? "on" : "off")", wrongMonitorAllowed: true) {
        start([LAPTOP, G9]); World.unplug("G9"); after(60); World.plug(DELL); UserDefaults.standard.set(auto, forKey: "autoApplyOnConnect"); after(20); World.change("laptop") { $0.captured = true }; after(5); choose(dellPreset); after(seconds)
        expect(World.app!.waitsForOtherApp(), "the menu does not say that the preset waits"); World.change("laptop") { $0.captured = false }; after(75); expectSetup("after the game", mirror: ["Dell"])
        World.unplug("Dell"); after(60); World.plug(G9); after(60); expectIdle("later with the G9") } } }
    // The G9 goes away right after the pick, so the setup takes the Dell. The user did not pick the Dell.
    for gap in [0.2, 1, 1.4] { for begin in [0.2, 1, 3] { scenario("a game captures the laptop, \(begin) s before that the G9 goes away, and \(gap) s before that the user picks a preset for it", wrongMonitorAllowed: true) {
        start([LAPTOP, DELL, G9]); World.app!.disableHiDPIAction(); after(20); choose(preset); after(gap); World.unplug("G9"); after(begin); World.change("laptop") { $0.captured = true }; after(20); World.change("laptop") { $0.captured = false }; after(75); expectIdle("after the game")
        World.plug(G9); after(75); expectSetup("the G9 is back") } } }
    scenario("a game captures the monitor after the start of a setup, and macOS had refused two mirrors before") { start([LAPTOP, G9], below, main: "laptop"); endTheApp(); World.mirrorFailures = 2
        func setups() -> Int { logLines.filter { $0.contains(">>> Auto-restoring preset") }.count }; let before = setups(); World.startApp(); for _ in 0..<800 where setups() < before + 3 { after(0.25) }
        expect(setups() == before + 3, "\(setups() - before) setups"); World.change("G9") { $0.captured = true }; after(60); World.change("G9") { $0.captured = false }; after(60); expectSetup("after the game", below, main: "laptop") }
    scenario("a game captures the new virtual display before its mirror, and Auto-Apply on Reconnect is off") { start([LAPTOP, G9], below, main: "laptop"); UserDefaults.standard.set(false, forKey: "autoApplyOnConnect"); endTheApp()
        World.startApp(); for _ in 0..<200 where World.named("virtual") == nil { after(0.1) }; World.change("virtual") { $0.captured = true }; after(75); expectSetup("later", below, main: "laptop") }
    scenario("a game captures the monitor for 0.55 s, 1 s after a display change, and macOS puts the mirror back with its own places") { if World.notifications.max()! > 1 { return }      // with late notifications the app cannot know it in time
        start([LAPTOP, G9], below, main: "laptop"); let id = World.app!.currentVirtualID; World.notify("a display change"); after(1)
        World.change("G9") { $0.captured = true; $0.mirrors = 0 }; World.macOSLayout(); World.notify("the game starts"); after(0.55)
        World.change("G9") { $0.captured = false; $0.mirrors = id }; World.macOSLayout(); World.notify("macOS puts the mirror back"); after(60); expectSetup("after the game", below, main: "laptop") }
    // The look at the mirror 1 s and 3 s after a setup. Without a mirror then, the app takes the preset back and says so. A game is another reason for that.
    for (begin, seconds) in [(0.5, 1.0), (0.5, 2.3), (0.9, 2.0), (0.9, 2.1), (0.9, 10), (0.9, 60)] {
        scenario("a game captures the monitor \(begin) s after the mirror of a setup for \(seconds) s, and macOS puts the mirror back 0.4 s after the end") { start([LAPTOP, G9], below, main: "laptop"); endTheApp(); World.startApp()
            for _ in 0..<200 where World.mirrored != ["G9"] { after(0.1) }; let id = World.app!.currentVirtualID; after(begin)
            World.change("G9") { $0.captured = true; $0.mirrors = 0 }; World.macOSLayout(); World.notify("the game starts"); after(seconds); quietly { World.change("G9") { $0.captured = false } }; after(0.4)
            if World.index(id) != nil && World.mirrored != ["G9"] { World.change("G9") { $0.mirrors = id }; World.notify("macOS puts the mirror back") }; after(60)
            expect(World.app!.isActive && World.app!.currentVirtualID == id && World.mirrored == ["G9"], "the preset is \(World.app!.isActive ? "on" : "off"), the mirror is on \(World.mirrored)"); expect(UserDefaults.standard.string(forKey: "lastActivePreset") == preset, "the saved preset is gone") } }
    scenario("the mirror of a setup does not hold") { start([LAPTOP, G9], below, main: "laptop"); endTheApp(); World.startApp(); for _ in 0..<200 where World.mirrored != ["G9"] { after(0.1) }; after(0.5)
        World.mirrorFails = ["G9"]; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout(); World.notify("macOS ends the mirror"); after(60); World.mirrorFails = []; after(60)
        expectIdle("later"); expect((UserDefaults.standard.string(forKey: "lastActivePreset") ?? "").isEmpty, "the preset is still saved") }
    for away in [1.5, 3, 30] { scenario("the mirror of a setup is lost, and the G9 is away for \(away) s at the second look") { start([LAPTOP, G9], below, main: "laptop"); endTheApp(); World.startApp(); for _ in 0..<200 where World.mirrored != ["G9"] { after(0.1) }; after(0.5)
        World.mirrorFails = ["G9"]; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout(); World.notify("macOS ends the mirror"); after(1.7); World.unplug("G9"); World.mirrorFails = []; after(away); World.plug(G9); after(60); expectSetup("back", below, main: "laptop") } }
    // The G9 leaves without a display change that the app can use, during a game on another display.
    for who in ["laptop", "virtual"] { scenario("the G9 leaves while the screens sleep and stays away, and a game holds the \(who) display") { start([LAPTOP, G9], below, main: "laptop")
        World.change(who) { $0.captured = true }; screensSleep(); after(5); World.unplug("G9"); after(60); screensWake(); after(90); expectIdle("90 s after the wake") } }
    // A game sets a smaller size on the display that it has captured, and macOS closes the gap. Those places are not the user's, also when the app ends in that time.
    for how in ["", ", a log out in that time", ", Quit in that time, and the user picks the preset later"] { for seconds in [0.5, 2, 30] {
        scenario("a game captures the laptop on the left and makes it smaller for \(seconds) s\(how)") { let user: Places = ["laptop": (-1728, 200)]; start([LAPTOP, G9], user, main: "laptop"); let x = World.named("virtual")!.x
            World.change("laptop") { $0.captured = true; $0.width = 1280; $0.height = 800 }; World.change("virtual") { $0.x = 1280 }; World.notify("the game starts"); after(seconds)
            if how.contains("log out") { endTheApp() }; if how.contains("Quit") { World.app!.quitApp(); after(5) }
            World.change("laptop") { $0.captured = false; $0.width = 1728; $0.height = 1117 }; if how.isEmpty { World.change("virtual") { $0.x = x } } else { World.macOSLayout() }; World.notify("the game ends"); after(20)
            if !how.isEmpty { World.startApp(); after(30) }; if how.contains("Quit") { choose(preset) }; after(60); expectSetup("later", user, main: "laptop") } } }
    // Each attempt that macOS refuses is a display change here, as a wrong mode of the monitor would be. After five of them the app makes a pause.
    for away in [1.0, 2, 3] { scenario("macOS refuses five mirrors, and then the G9 is away for \(away) s") { start([LAPTOP, G9], below, main: "laptop"); let id = World.app!.currentVirtualID
        World.refusalsAreChanges = true; World.mirrorFailures = 5; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout(); World.notify("the mirror ends"); for _ in 0..<40 where World.mirrorFailures > 0 { after(0.5) }; expect(World.mirrorFailures == 0, "\(World.mirrorFailures) refusals to come")
        World.unplug("G9"); after(away); World.plug(G9); let back = Clock.now; after(30); expectMirror(after: back, within: 10); expectSetup("back", below, main: "laptop"); expect(World.app!.currentVirtualID == id, "a new virtual display") } }
    scenario("macOS refuses five mirrors, and then the Mac wakes") { start([LAPTOP, G9], below, main: "laptop"); let id = World.app!.currentVirtualID
        World.refusalsAreChanges = true; World.mirrorFailures = 5; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout(); World.notify("the mirror ends"); for _ in 0..<40 where World.mirrorFailures > 0 { after(0.5) }; macWakes(); after(30)
        expectSetup("awake", below, main: "laptop"); expect(World.app!.currentVirtualID == id, "a new virtual display") }
    for seconds in [25.0, 40, 65, 70, 75, 130, 245, 250, 255, 490, 725] { scenario("another app holds the monitor for \(Int(seconds)) s without a capture, and each attempt is a display change") { start([LAPTOP, G9], below, main: "laptop"); let id = World.app!.currentVirtualID
        World.refusalsAreChanges = true; World.mirrorFails = ["G9"]; World.change("G9") { $0.mirrors = 0; $0.sizeOfOtherApp = (1920, 1080) }; World.macOSLayout(); World.notify("the show starts"); after(seconds)
        World.mirrorFails = []; World.change("G9") { $0.sizeOfOtherApp = nil }; let end = Clock.now; World.notify("the show ends"); after(45); expectMirror(after: end, within: 31); expectSetup("after the show", below, main: "laptop"); expect(World.app!.currentVirtualID == id, "a new virtual display") } }
    for seconds in [30.0, 300] { for how in ["", ", the monitor leaves for 5 s in that time", ", the Mac sleeps and wakes in that time"] {
        scenario("a game captures the virtual display with another size for \(Int(seconds)) s\(how)") { start([LAPTOP, G9], below, main: "laptop"); let id = World.app!.currentVirtualID
            func size(_ width: Int, _ height: Int, captured: Bool) { let i = World.index(id)!; World.displays[i].width = width; World.displays[i].height = height; World.displays[i].captured = captured; World.macOSLayout() }
            func saved() -> [String] { (UserDefaults.standard.dictionary(forKey: "savedDisplayArrangements") ?? [:]).keys.sorted() }
            let before = saved(); size(1600, 1200, captured: true); World.notify("the game starts"); after(20)
            if how.contains("leaves") { World.unplug("G9"); after(5); World.plug(G9) }
            if how.contains("sleeps") { screensSleep(); after(60); macWakes() }
            after(seconds); if World.index(id) != nil { size(5120, 1440, captured: false) }; World.notify("the game ends"); after(60)
            expectSetup("after the game", below, main: "laptop"); expect(World.app!.currentVirtualID == id, "a new virtual display")
            expect(saved() == before, "places were saved for \(saved().filter { !before.contains($0) })") } } }
    // macOS 27 opens the app again when it ends with its icon in the menu bar while the displays change (measured on macOS 27.2).
    for how in ["Quit in the menu", "macOS ends the app"] {
        scenario("\(how): the menu bar icon goes before the displays change") { start([LAPTOP, G9], below, main: "laptop"); let before = logLines.count
            if how.hasPrefix("Quit") { World.app!.quitApp() } else { NSApp.terminate(nil) }; after(5); let lines = Array(logLines[before...])
            guard let icon = lines.firstIndex(where: { $0.contains("the menu bar icon is gone") }), let change = lines.firstIndex(where: { $0.contains("the app ends the mirror") }) else { return expect(false, "no icon or no mirror ended") }
            expect(icon < change, "the displays changed first"); expect(lines.filter { $0.contains("the app ends the mirror") }.count == 1, "more than one teardown")
            expect((UserDefaults.standard.string(forKey: "lastActivePreset") == nil) == how.hasPrefix("Quit"), "the saved preset is \(UserDefaults.standard.string(forKey: "lastActivePreset") ?? "gone")") } }
    scenario("one monitor: the virtual display is gone, the G9 stays") { start([LAPTOP, G9], below); let id = World.app!.currentVirtualID
        World.displays.removeAll { $0.id == id }; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout(); World.notify("macOS removes the virtual display"); after(45)
        expectSetup("later", below); expect(World.app!.currentVirtualID != id, "the old virtual display") }
    scenario("one monitor: the mirror ends by itself") { start([LAPTOP, G9], below); let id = World.app!.currentVirtualID; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout(); World.notify("the mirror ends"); after(20)
        expectSetup("later", below); expect(World.app!.currentVirtualID == id, "a new virtual display") }
    scenario("one monitor: the mirror never works") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(900)
        expect(World.nextVirtualID <= 103, "\(World.nextVirtualID - 100) setups"); expectIdle("later") }
    scenario("one monitor: Auto-Apply on Reconnect is off") { start([LAPTOP, G9]); UserDefaults.standard.set(false, forKey: "autoApplyOnConnect")
        World.unplug("G9"); after(60); World.plug(G9); after(90); expectIdle("back") }
    scenario("two monitors: Auto-Apply is off, the G9 goes away, the Mac sleeps, a log out, the G9 is back at the log in") { start([DELL, G9]); UserDefaults.standard.set(false, forKey: "autoApplyOnConnect")
        World.unplug("G9"); after(40); screensSleep(); after(60); macWakes(); after(30); World.app?.applicationWillTerminate(Notification(name: Notification.Name("end"))); World.endApp(); quietly { World.plug(G9) }
        World.startApp(); after(60); expectSetup("after the log in") }
    scenario("one monitor: the user switched HiDPI off") { start([LAPTOP, G9]); World.app!.disableHiDPIAction(); after(60); expectIdle("off")
        World.unplug("G9"); after(60); World.plug(G9); after(90); expectIdle("back") }
    scenario("one monitor: another preset") { start([LAPTOP, G9], below); let t = Clock.now; choose(otherPreset); after(60); expectSetup("on"); expectMirror(after: t, within: 25)
        expect(World.named("virtual")?.width == 4389, "the size is \(World.named("virtual")?.width ?? 0)"); choose(preset); after(60); expectSetup("and back", below) }
    scenario("one monitor: another preset, Auto-Restore After Crash is off") { start([LAPTOP, G9]); UserDefaults.standard.set(false, forKey: "autoRestoreOnCrash")
        choose(otherPreset); after(60); expectSetup("on"); note("macOS", "a crash"); World.endApp(); World.startApp(); after(60); expectIdle("after a crash") }
    scenario("one monitor: a preset by hand, the waiting flag of an old disconnect is still set") { start([LAPTOP, G9]); World.app!.wasDisconnected = true
        UserDefaults.standard.set(true, forKey: "wasDisconnected"); choose(otherPreset); after(60); expectSetup("on"); expect(World.starts == 2, "\(World.starts) starts") }
    scenario("one monitor: Auto-Apply is off, a preset by hand after a disconnect, then a crash") { start([LAPTOP, G9]); UserDefaults.standard.set(false, forKey: "autoApplyOnConnect"); World.unplug("G9"); after(30)
        quietly { World.plug(G9) }; World.app!.wasDisconnected = true; choose(preset); after(60); expectSetup("by hand"); note("macOS", "a crash"); World.endApp(); World.startApp(); after(60); expectSetup("after a crash") }
    scenario("one monitor: Auto-Apply is off, a preset by hand with a left-over virtual display") { start([LAPTOP, G9]); UserDefaults.standard.set(false, forKey: "autoApplyOnConnect"); World.app!.isActive = false; World.app!.currentVirtualID = 0
        World.app!.wasDisconnected = true; UserDefaults.standard.set(true, forKey: "wasDisconnected"); choose(otherPreset); after(60); expectSetup("on"); expect(World.starts == 2, "\(World.starts) starts") }

    // A second choice while the setup of the first one runs.
    for early in [1.0, 2, 3, 4, 4.4] { scenario("two choices: the mode of the monitor itself, \(early) s after a preset") { start([LAPTOP, G9]); World.app!.disableHiDPIAction(); after(60)
        choose(preset); after(early); choose(ownPreset); after(120); expectIdle("later") } }
    for early in [4.0, 5, 6] { scenario("two choices: the mode of the monitor itself, \(early) s after a start") { start([LAPTOP, G9]); World.app!.relaunchApp(); after(6 + early); choose(ownPreset); after(120); expectIdle("later") } }
    for early in [2.0, 3, 4] { scenario("two choices: a second preset after \(early) s, and the monitor leaves 1 s later") { start([LAPTOP, G9], below); World.app!.disableHiDPIAction(); after(60)
        choose(otherPreset); after(early); choose(preset); after(1); World.unplug("G9"); after(120); expectIdle("away"); World.plug(G9); after(60); expectSetup("back", below) } }
    for away in [0.5, 1, 2, 3] { scenario("a preset by hand, the monitor leaves after \(away) s") { start([LAPTOP, G9], below); World.app!.disableHiDPIAction(); after(60)
        choose(preset); after(away); World.unplug("G9"); after(60); expectIdle("away"); World.plug(G9); after(60); expectSetup("back", below) } }

    // A wake stops a restore that is about to start.
    for there in [0.5, 1, 2] { scenario("a wake: the app waits, the G9 is there for \(there) s and then away for 20 s") { start([LAPTOP, G9], below); World.unplug("G9"); after(60); screensSleep(); after(600)
        quietly { World.plug(G9) }; World.notify("the displays at the wake"); after(0.2); macWakes(); after(there); World.unplug("G9"); after(20); World.plug(G9); after(60); expectSetup("back", below) } }
    scenario("a wake: the G9 returns, the Mac sleeps at once, and after the wake the G9 needs 20 s") { start([LAPTOP, G9], below); World.unplug("G9"); after(60); World.plug(G9); after(1.5); screensSleep(); macWakes(); after(1)
        World.unplug("G9"); after(20); World.plug(G9); after(60); expectSetup("back", below) }

    // A second external monitor.
    for gap in [3.0, 20] { scenario("two monitors: both away 60 s, the Dell first, the G9 \(gap) s later") { start([LAPTOP, DELL, G9], left); World.unplug("G9", "Dell"); after(60)
        World.plug(DELL); after(gap); World.plug(G9); after(60); expectSetup("back", left) } }
    scenario("two monitors: both away 60 s, the G9 first") { start([LAPTOP, DELL, G9], left); World.unplug("G9", "Dell"); after(60)
        World.plug(G9); after(3); World.plug(DELL); after(60); expectSetup("back", left) }
    scenario("two monitors: both away 60 s, back at once") { start([LAPTOP, DELL, G9], left); World.unplug("G9", "Dell"); after(60)
        quietly { World.plug(DELL) }; World.plug(G9); after(60); expectSetup("back", left) }
    scenario("two monitors: the Dell back after 3 s, the G9 after 8 s") { start([LAPTOP, DELL, G9], left); World.unplug("G9", "Dell"); after(3)
        World.plug(DELL); after(5); World.plug(G9); after(60); expectSetup("back", left) }
    for late in [2.0, 6, 20] { scenario("two monitors: a wake, the Dell after 1 s, the G9 after \(late) s") { start([LAPTOP, DELL, G9], left); screensSleep(); World.unplug("G9", "Dell"); after(600)
        macWakes(); after(1); World.plug(DELL); after(late - 1); World.plug(G9); after(90); expectSetup("awake", left) } }
    scenario("two monitors: the app waits, a wake, the Dell first") { start([LAPTOP, G9]); World.unplug("G9"); after(60); screensSleep(); after(600)
        macWakes(); after(1); World.plug(DELL); after(19); World.plug(G9); after(60); expectSetup("back") }
    scenario("two monitors: the screens sleep, the Dell back first") { start([LAPTOP, DELL, G9], left); screensSleep(); World.unplug("G9", "Dell"); after(600); screensWake()
        after(1); World.plug(DELL); after(5); World.plug(G9); after(60); expectSetup("awake", left) }
    for late in [5.0, 60] { scenario("two monitors: the app starts with the Dell, the G9 comes after \(late) s") { start([LAPTOP, DELL], launch: false); World.startApp(); after(late)
        World.plug(G9); after(60); expectSetup("connected") } }
    scenario("two monitors: the app starts with both") { start([LAPTOP, DELL, G9]); expectSetup("start") }
    scenario("two monitors: no monitor is saved, only the Dell is there", wrongMonitorAllowed: true) { start([LAPTOP, DELL], bound: nil); expectSetup("start", mirror: ["Dell"]) }
    scenario("two monitors: the G9 away 3 s") { start([LAPTOP, DELL, G9], left); let t = Clock.now; World.unplug("G9"); after(3); World.plug(G9); after(60); expectSetup("back", left); expectMirror(after: t, within: 8)
        expect(World.starts == 1, "the app restarted") }
    for first in [true, false] { scenario("two monitors: the G9 off for 8 h\(first ? ", no laptop display, the Dell is first in the list" : "")") { start(first ? [DELL, G9] : [LAPTOP, DELL, G9], left); World.unplug("G9"); after(8 * 3600)
        expectIdle("night"); World.plug(G9); after(60); expectSetup("morning", left) } }
    scenario("two monitors: five nights") { start([LAPTOP, DELL, G9], left); for _ in 0..<5 { World.unplug("G9"); after(8 * 3600); World.plug(G9); after(3600) }
        expectSetup("later", left); expect(World.starts <= 6, "\(World.starts) starts") }
    scenario("two monitors: the G9 away 6 s in the wait before the mirror") { start([LAPTOP, DELL, G9], launch: false); World.startApp(); after(4.5); World.unplug("G9"); after(6); World.plug(G9); after(90); expectSetup("back") }
    scenario("two monitors: the G9 back, and 2.5 s later away for 10 s") { start([LAPTOP, DELL, G9], left); World.unplug("G9", "Dell"); after(60); quietly { World.plug(DELL) }; World.plug(G9); after(2.5)
        World.unplug("G9"); after(10); World.plug(G9); after(90); expectSetup("back", left) }
    scenario("two monitors: the Dell away 60 s") { start([LAPTOP, DELL, G9], left); let id = World.app!.currentVirtualID; World.unplug("Dell"); after(60); World.plug(DELL); after(60); expectSetup("back", left)
        expect(World.app!.currentVirtualID == id, "a new virtual display") }
    scenario("two monitors: the G9 leaves the display list in the mirror") { var g9 = G9; g9.deepMirror = true; start([LAPTOP, DELL, g9], left); expectSetup("start", left); after(600); expectSetup("later", left)
        World.app!.relaunchApp(); after(60); expectSetup("after a restart", left); expect(World.starts == 2, "\(World.starts) starts") }

    // A laptop at two desks.
    scenario("two desks: an hour at the Dell, back to the G9") { start([LAPTOP, G9], below); World.unplug("G9"); after(60); World.plug(DELL); after(3600); expectIdle("at the Dell")
        World.unplug("Dell"); after(60); World.plug(G9); after(60); expectSetup("back", below) }
    scenario("two desks: the same, asleep on the way") { start([LAPTOP, G9], below); World.unplug("G9"); after(60); World.plug(DELL); after(3600); World.unplug("Dell"); after(60); screensSleep(); after(600)
        macWakes(); after(1); World.plug(G9); after(90); expectSetup("back", below) }
    scenario("two desks: the Dell 5 s after the G9 went away") { start([LAPTOP, G9], below); World.unplug("G9"); after(5); World.plug(DELL); after(600); expectIdle("at the Dell") }
    for same in [false, true] { scenario("two desks: asleep at the G9, awake at the Dell\(same ? ", which has the display ID of the G9" : "")") { start([LAPTOP, G9], below); screensSleep(); after(5)
        let dell = same ? moved(DELL, id: 1) : DELL
        quietly { World.unplug("G9"); World.plug(dell) }; World.notify("the displays at the wake"); macWakes(); after(600); expectIdle("at the Dell")
        World.unplug("Dell"); after(60); World.plug(G9); after(60); expectSetup("back", below) } }
    scenario("two desks: a preset by hand for the Dell", wrongMonitorAllowed: true) { start([LAPTOP, G9]); World.unplug("G9"); after(60); World.plug(DELL); after(30); choose(dellPreset); after(60)
        expectSetup("by hand", mirror: ["Dell"]); choose("4k-1920x1080"); after(60); expectSetup("another preset", mirror: ["Dell"])
        World.unplug("Dell"); after(60); World.plug(DELL); after(60); expectSetup("away and back", mirror: ["Dell"]); World.plug(G9); after(60); expectSetup("the G9 comes too", mirror: ["Dell"]) }
    // Versions before 1.3.1 could save the other monitor. The user then picks a preset of the G9 again.
    for auto in [true, false] {
        scenario("the Dell is the saved monitor, and the user picks a G9 preset\(auto ? "" : ", Auto-Apply is off")", wrongMonitorAllowed: true) { start([LAPTOP, DELL, G9], bound: DELL)
            UserDefaults.standard.set(auto, forKey: "autoApplyOnConnect"); expectSetup("start", mirror: ["Dell"]); choose(preset); after(60); expectSetup("picked"); expect(World.starts == 2, "\(World.starts) starts")
            World.arrange(left, main: "G9"); after(20); World.unplug("G9"); after(3); World.plug(G9); after(60); expectSetup("a dropout", left); World.app!.relaunchApp(); after(60); expectSetup("a restart", left) }
        scenario("the Dell is the saved monitor, HiDPI is off, and the user picks a G9 preset\(auto ? "" : ", Auto-Apply is off")", wrongMonitorAllowed: true) { start([LAPTOP, DELL, G9], bound: DELL)
            UserDefaults.standard.set(auto, forKey: "autoApplyOnConnect"); World.app!.disableHiDPISync(); after(10); expectIdle("off"); choose(otherPreset); after(60); expectSetup("picked"); expect(World.starts == 1, "\(World.starts) starts") }
    }
    for (width, height, monitor) in [(4608, 1296, "G9"), (2304, 1296, "Dell")] as [(UInt32, UInt32, String)] { for off in [false, true] {
        scenario("the Dell is the saved monitor, and the user picks a custom scale with \(width)x\(height)\(off ? ", HiDPI is off" : "")", wrongMonitorAllowed: true) { start([LAPTOP, DELL, G9], bound: DELL)
            if off { World.app!.disableHiDPISync(); after(10) }
            World.app!.applyCustomConfig(PresetConfig(name: "Custom", width: 2 * width, height: 2 * height, logicalWidth: width, logicalHeight: height, ppi: 140, hiDPI: true)); after(60)
            expectSetup("picked", mirror: [monitor]); expect(World.named("virtual")?.width == Int(width), "the virtual display has \(World.named("virtual")?.width ?? 0) points") } } }
    scenario("the Dell is the saved monitor, and the app waits for it") { start([LAPTOP, G9], bound: DELL); after(60); expectIdle("start"); choose(preset); after(60); expectSetup("picked") }
    scenario("the Dell is the saved monitor, and the user picks a preset for it", wrongMonitorAllowed: true) { start([LAPTOP, DELL, G9], bound: DELL); choose(dellPreset); after(60); expectSetup("picked", mirror: ["Dell"]) }
    scenario("the Dell is the saved monitor, and the user picks a G9 preset without a G9", wrongMonitorAllowed: true) { start([LAPTOP, DELL], bound: DELL); choose(otherPreset); after(60); expectSetup("picked", mirror: ["Dell"]) }
    let wide = Display(id: 4, name: "wide", vendor: 0x10AC, model: 0x4001, serial: 557, width: 2560, height: 720, native: CGSize(width: 5120, height: 1440), widthInMM: 1200)
    scenario("a 32:9 monitor of another maker is the saved one, and the user picks a G9 preset for it", wrongMonitorAllowed: true) { start([LAPTOP, wide, G9], bound: wide)
        expectSetup("start", mirror: ["wide"]); choose(otherPreset); after(60); expectSetup("picked", mirror: ["wide"]) }
    // With Adaptive Sync, the mirrored monitor can leave the display list. It is still the monitor in use.
    let small = Display(id: 8, name: "small G9", vendor: 0x4C2D, model: 0x7110, serial: 900, width: 2560, height: 720, native: CGSize(width: 5120, height: 1440), widthInMM: 1200)
    func deep(_ d: Display) -> Display { var d = d; d.deepMirror = true; return d }
    for others in [[LAPTOP, small], [LAPTOP, DELL, small], [LAPTOP, DELL]] { for g9 in [G9, deep(G9)] {
        scenario("two G9 monitors: with \(others.map { $0.name })\(g9.deepMirror ? ", out of the list in the mirror" : "")") { start(others + [g9]); after(20); expectSetup("start"); choose(otherPreset); after(60); expectSetup("picked") } } }
    scenario("the Dell is the saved monitor and out of the list in the mirror, and the user picks a G9 preset", wrongMonitorAllowed: true) { start([LAPTOP, deep(DELL), G9], bound: DELL); after(20)
        expectSetup("start", mirror: ["Dell"]); choose(preset); after(60); expectSetup("picked") }
    scenario("a 32:9 monitor of another maker is out of the list in the mirror, and the user picks a G9 preset for it", wrongMonitorAllowed: true) { start([LAPTOP, deep(wide), G9], bound: wide); after(20)
        expectSetup("start", mirror: ["wide"]); choose(otherPreset); after(60); expectSetup("picked", mirror: ["wide"]) }
    for wait in [1.0, 5, 10, 15, 30] { for wake in [false, true] {
        scenario("the Dell is the saved monitor, it goes away\(wake ? " in a sleep" : ""), and the user picks a G9 preset \(wait) s later", wrongMonitorAllowed: true) { start([LAPTOP, DELL, G9], bound: DELL)
            if wake { screensSleep() }
            World.unplug("Dell"); if wake { after(600); macWakes() }
            after(wait); while World.app == nil { after(1) }          // it can be between its end and its new start
            choose(otherPreset); after(90); expectSetup("picked"); World.plug(DELL); after(60); expectSetup("the Dell is back") } } }
    scenario("the 32:9 monitor of another maker goes away, and the user picks a G9 preset 3 s later", wrongMonitorAllowed: true) { start([LAPTOP, wide, G9], bound: wide); World.unplug("wide"); after(3)
        choose(otherPreset); after(5); World.plug(wide); after(60); expectSetup("back", mirror: ["wide"]) }
    scenario("the G9 is away for a moment, and the user picks a preset with the small G9 there") { start([LAPTOP, small, G9]); World.unplug("G9"); after(3); choose(otherPreset); after(5); World.plug(G9); after(60); expectSetup("back") }
    scenario("no monitor is saved, macOS gives no size for the G9, and the user picks a G9 preset") { var g9 = G9; g9.widthInMM = 0; start([LAPTOP, DELL, g9], bound: nil, launch: false); UserDefaults.standard.set(nil, forKey: "lastActivePreset")
        World.startApp(); after(20); expectIdle("start"); choose(preset); after(60); expectSetup("picked") }
    scenario("two desks: HiDPI switched off at the Dell") { start([LAPTOP, G9]); World.unplug("G9"); after(60); World.plug(DELL); after(30); World.app!.disableHiDPISync(); after(30); World.unplug("Dell"); after(30)
        World.plug(G9); after(90); expectIdle("back") }
    scenario("only the laptop display for 10 minutes, with a wake") { start([LAPTOP]); macWakes(); after(600); expectIdle("later"); expect(World.starts == 1, "\(World.starts) starts") }

    // Which display is the saved monitor.
    let hdmi = moved(G9, id: 5, model: 0x73D0), noSerial = moved(G9, id: 6, model: 0x73D0, serial: 0), twin = moved(G9, id: 7, serial: 778)
    for (name, d) in [("another product ID and the same serial number", hdmi), ("another product ID and no serial number", noSerial)] {
        scenario("identity: back after 60 s with \(name)") { start([LAPTOP, G9], below); World.unplug("G9"); after(60); World.plug(d); after(60); expectSetup("back", below) }
        scenario("identity: back after 3 s with \(name)") { start([LAPTOP, G9], below); World.unplug("G9"); after(3); World.plug(d); after(60); expectSetup("back", below) } }
    for back in [true, false] { scenario("identity: a new display ID after 3 s, macOS puts the mirror back: \(back)") { start([LAPTOP, G9], below, main: "laptop"); World.unplug("G9"); after(3)
        World.plug(moved(G9, id: 8), mirrorBack: back); after(60); expectSetup("back", below, main: "laptop")
        World.arrange(["laptop": (0, -1117)], main: "laptop"); after(20); macWakes(); after(30); expectSetup("moved by the user, then a wake", ["laptop": (0, -1117)], main: "laptop") } }
    for flip in [false, true] { scenario("identity: the G9 on two cables, the list \(flip ? "changes its order" : "keeps its order")") { var second = hdmi; second.name = "G9 on HDMI"; start([LAPTOP, second, G9])
        expectSetup("start"); if flip { World.displays.reverse() }; World.notify("a change"); after(40); expectSetup("later"); expect(World.mirrorCalls.count == 1, "\(World.mirrorCalls.count) mirrors") } }
    scenario("identity: the G9 on two cables with one product ID, the list changes its order") { var second = moved(G9, id: 5); second.name = "G9 on HDMI"; start([LAPTOP, G9, second]); expectSetup("start")
        World.displays.reverse(); World.notify("a change"); after(40); expectSetup("later"); expect(World.mirrorCalls.count == 1, "\(World.mirrorCalls.count) mirrors") }
    scenario("identity: a new display ID in one step, macOS puts the mirror back") { start([LAPTOP, G9], below, main: "laptop"); quietly { World.unplug("G9") }; World.plug(moved(G9, id: 8), mirrorBack: true); after(20)
        expectSetup("back", below, main: "laptop") }
    var other = twin; other.name = "the other G9"
    let beside: Places = ["laptop": (600, 1440), "the other G9": (5120, 0)]
    for away in [3.0, 60.0, 28800.0] { scenario("identity: two monitors of one model, one of them away \(away) s") { start([LAPTOP, other, G9], beside); expectSetup("start", beside); World.unplug("G9"); after(away)
        if away > 3 { expectIdle("away") }; World.plug(G9); after(60); expectSetup("back", beside) } }
    scenario("identity: two monitors of one model leave a dock, the other one is back first") { start([LAPTOP, other, G9], beside); World.unplug("G9", "the other G9"); after(60); World.plug(other); after(5); World.plug(G9); after(60); expectSetup("back", beside) }
    scenario("identity: a new monitor of the same model in place of the old one", wrongMonitorAllowed: true) { start([LAPTOP, G9]); World.unplug("G9"); after(60); World.plug(other); after(60); expectSetup("new", mirror: ["the other G9"]) }
}

/// Which monitor gets a preset that the user picks with HiDPI off.
func choiceCases() {
    let custom = PresetConfig(name: "Custom", width: 9216, height: 2592, logicalWidth: 4608, logicalHeight: 1296, ppi: 140, hiDPI: true)

    // The user picks a preset with HiDPI off, and the monitor goes away in the next seconds. Another monitor must not get the preset.
    for saved in [G9, nil] as [Display?] { for others in [[LAPTOP, DELL], [DELL], [LAPTOP]] { for leaves in [0.2, 0.5, 1, 1.4, 1.6, 2, 3, 4, 4.4] { for away in [6.0, 60] { for own in [false, true] {
        scenario("a preset picked with HiDPI off, \(saved == nil ? "no monitor" : "the G9") is saved, \(others.map { $0.name }) stay: the G9 leaves \(leaves) s later for \(Int(away)) s\(own ? ", a custom scale" : "")") {
            startIdle(others + [G9], saved: saved); if own { World.app!.applyCustomConfig(custom) } else { choose(preset) }; after(leaves); World.unplug("G9"); after(away); expect(World.mirrored.isEmpty, "away: the mirror is on \(World.mirrored)")
            World.plug(G9); after(90); expectSetup("back"); expectG9Saved(); expect(World.named("virtual")?.width == (own ? 4608 : 5120), "the size is \(World.named("virtual")?.width ?? 0)") } } } } } }
    var big = LG; big.widthInMM = 700
    for saved in [big, nil] as [Display?] { for leaves in [0.5, 1.4, 3] {
        scenario("a preset picked with HiDPI off for the LG, \(saved == nil ? "no monitor" : "the LG") is saved: it leaves \(leaves) s later for 60 s, and the Dell stays", wrongMonitorAllowed: true) { startIdle([LAPTOP, DELL, big], saved: saved); choose(dellPreset); after(leaves)
            World.unplug("LG"); after(60); expectIdle("away"); World.plug(big); after(90); expectSetup("back", mirror: ["LG"]); expect(Set(World.mirrorCalls.map { $0.name }) == ["LG"], "mirrors on \(World.mirrorCalls.map { $0.name })") } } }
    for leaves in [0.5, 1.4, 3] { scenario("a preset picked for the Dell while the G9 is away: the Dell leaves \(leaves) s later, and the G9 comes first", wrongMonitorAllowed: true) { startIdle([LAPTOP, DELL], saved: G9); choose(dellPreset); after(leaves)
        World.unplug("Dell"); after(20); World.plug(G9); after(60); expectIdle("with the G9"); World.plug(DELL); after(60); expectSetup("back", mirror: ["Dell"]); expect(!World.mirrorCalls.contains { $0.name == "G9" }, "a mirror on the G9") } }
    // A new monitor. The choice counts for it from the start, also when the first setup stops.
    for (what, act) in [("changes its refresh rate", { World.change("Dell") { $0.rate = 75 }; World.notify("another rate") }), ("goes away for 5 s", { World.unplug("Dell"); after(5); World.plug(DELL) })] as [(String, () -> Void)] {
        scenario("a preset picked for a new monitor, the G9 is saved: the new one \(what) before the mirror", wrongMonitorAllowed: true) { startIdle([LAPTOP, DELL], saved: G9); choose(dellPreset); after(3); act(); after(90); expectSetup("later", mirror: ["Dell"]); expect(savedMonitor() == 555, "the saved monitor has the serial number \(savedMonitor())") } }
    // The saved G9 is away for a moment when the user picks. It is still the monitor of the preset.
    for name in [preset, dellPreset] { for back in [0.3, 0.7, 1.2] { scenario("a preset (\(name)) picked with HiDPI off while the saved G9 is away for a moment, it is back \(back) s later") { startIdle([LAPTOP, DELL, G9], saved: G9); World.unplug("G9"); after(1); choose(name)
        after(back); World.plug(G9); after(60); expectSetup("later"); expectG9Saved() } } }
    scenario("a preset picked with HiDPI off for the G9, the Dell is saved, and the G9 is away for a moment", wrongMonitorAllowed: true) { startIdle([LAPTOP, DELL, G9], saved: DELL); World.unplug("G9"); after(1); choose(preset); after(1); World.plug(G9); after(60); expectSetup("later") }
    // The saved G9 is in a dropout, and the Dell stays. A preset with the shape of a G9 is not for the Dell then.
    let g9of49 = Display(id: 1, name: "G9", vendor: 0x4C2D, model: 0x7053, serial: 777, width: 2560, height: 720, native: CGSize(width: 5120, height: 1440), rate: 120, widthInMM: 1190)
    for (inch, g9) in [(57, G9), (49, g9of49)] { for back in [1.0, 4, 9, 60] { for old in [false, true] {
        scenario("a G9 preset picked with HiDPI off 2 s after the saved \(inch)-inch G9 went away, it is back \(Int(back)) s later, and the Dell stays\(old ? ", an old virtual display is there" : "")") {
            startIdle([LAPTOP, DELL, g9], saved: g9); if old { World.displays.append(oldVirtual) }; World.unplug("G9"); after(2); choose(preset); after(back); World.plug(g9); after(5); World.unplug("old virtual")
            after(90); expectSetup("later"); expectG9Saved() } } } }
    scenario("a G9 preset picked with HiDPI off 2 s after the saved G9 went away, the Dell stays, Auto-Apply is off, and the user picks again") { startIdle([LAPTOP, DELL, G9], saved: G9); settings.set(false, forKey: "autoApplyOnConnect")
        World.unplug("G9"); after(2); choose(preset); after(9); World.plug(G9); after(60); expectIdle("later"); expectG9Saved(); choose(preset); after(60); expectSetup("picked again") }
    scenario("a G9 preset picked with HiDPI off for the Dell, the LG is saved and away", wrongMonitorAllowed: true) { startIdle([LAPTOP, DELL], saved: LG); choose(preset); after(60); expectSetup("later", mirror: ["Dell"]) }
    let philips = Display(id: 6, name: "Philips", vendor: 0x410C, model: 0x0914, serial: 333, width: 2560, height: 720, native: CGSize(width: 5120, height: 1440), rate: 120, widthInMM: 1190)
    for old in [false, true] { for leaves in [false, true] { scenario("a G9 preset picked with HiDPI off for a 32:9 monitor of another maker, the G9 is saved and away\(leaves ? ", and that monitor leaves 1 s later for 9 s" : "")\(old ? ", an old virtual display is there" : "")", wrongMonitorAllowed: true) {
        startIdle([LAPTOP, DELL, philips], saved: G9); if old { World.displays.append(oldVirtual) }; choose(preset); after(1); if leaves { World.unplug("Philips"); after(9); World.plug(philips) }; after(5); World.unplug("old virtual"); after(90); expectSetup("later", mirror: ["Philips"]) } } }
    // A wider monitor is there too, or the 32:9 monitor is in a mode of another shape, at a rate that its native size does not have.
    let tv = Display(id: 21, name: "TV", vendor: 0x1E6D, model: 0x5555, serial: 700, width: 1920, height: 1080, widthInMM: 1430)
    var smallMode = philips; smallMode.width = 1920; smallMode.height = 1080; smallMode.rate = 75; smallMode.nativeRates = [60, 120]; smallMode.modeWithoutMirror = (1920, 1080)
    for (what, displays) in [("next to a wider TV", [LAPTOP, tv, philips]), ("in a mode of 1920x1080 at 75 Hz", [LAPTOP, smallMode])] { scenario("a G9 preset picked with HiDPI off for a 32:9 monitor of another maker \(what), the G9 is saved and away", wrongMonitorAllowed: true) {
        startIdle(displays, saved: G9); choose(preset); after(60); expectSetup("later", mirror: ["Philips"]) } }
    scenario("a G9 preset picked with HiDPI off, the Dell is saved, a 32:9 monitor of another maker and the G9 are there") { startIdle([LAPTOP, DELL, philips, G9], saved: DELL); choose(preset); after(60); expectSetup("later"); expectG9Saved() }
    // The G9 was there at the choice, and it leaves before the setup is complete. Nobody else gets the preset, also when one of the others has the shape and another one is wider.
    let strip = Display(id: 30, name: "strip", vendor: 0x0E58, model: 0x1450, serial: 0, width: 1280, height: 360, native: CGSize(width: 2560, height: 720), rate: 60, widthInMM: 355)
    for (what, others) in [("the Dell and a small 32:9 display", [LAPTOP, DELL, strip]), ("a wider TV and a 32:9 monitor of another maker", [LAPTOP, tv, philips]), ("a 32:9 monitor of another maker in a mode of 1920x1080 at 75 Hz", [LAPTOP, smallMode])] { for saved in [G9, nil] as [Display?] { for leaves in [0.2, 0.5, 1.4, 1.6, 3] {
        scenario("a G9 preset picked with HiDPI off, \(saved == nil ? "no monitor" : "the G9") is saved, it leaves \(leaves) s later for 6 s, there: \(what)") { startIdle(others + [G9], saved: saved); choose(preset); after(leaves); World.unplug("G9"); after(6); World.plug(G9); after(90)
            expectSetup("back"); expectG9Saved(); choose(preset); after(60); expectSetup("picked again") } } } }
    // A small side display has the shape too, but it is no monitor for a G9 preset.
    for on in [true, false] { scenario("a small 32:9 display is next to the Dell, HiDPI is \(on ? "on" : "off"): a G9 preset, and then one for the Dell", wrongMonitorAllowed: true) { if on { start([LAPTOP, DELL, strip], bound: DELL) } else { startIdle([LAPTOP, DELL, strip], saved: DELL) }; after(30)
        for p in [preset, dellPreset] { choose(p); after(60); expectSetup(p, mirror: ["Dell"]) } } }
    for (what, others) in [("a small 32:9 display", [LAPTOP, strip]), ("the Dell and a small 32:9 display", [LAPTOP, DELL, strip])] { scenario("a G9 preset picked with HiDPI off 2 s after the saved G9 went away, there: \(what), and picked again when it is back") {
        startIdle(others + [G9], saved: G9); World.unplug("G9"); after(2); choose(preset); after(4); World.plug(G9); after(90); expectSetup("back"); choose(preset); after(60); expectSetup("picked again"); expectG9Saved() } }
    let fullHD = Display(id: 34, name: "3840x1080", vendor: 0x410C, model: 0x0915, serial: 334, width: 1920, height: 540, native: CGSize(width: 3840, height: 1080), rate: 144, widthInMM: 1190)
    scenario("a G9 preset picked with HiDPI off for a 32:9 monitor of another maker with 3840x1080, the Dell is saved and there", wrongMonitorAllowed: true) { startIdle([LAPTOP, DELL, fullHD], saved: DELL); choose(preset); after(60); expectSetup("later", mirror: ["3840x1080"]) }
    // A G9 comes before a 32:9 monitor of another maker, also when that one is wider or the first in the list. The other one keeps the preset when it has it, or when it is saved.
    for wider in [0.0, 6] { var other = philips; other.widthInMM += wider; let what = "the 49-inch G9 and a 32:9 monitor of another maker that is \(Int(wider)) mm wider are there"
        for saved in [nil, DELL, other] as [Display?] { scenario("a G9 preset picked with HiDPI off, \(saved.map { "the " + $0.name } ?? "no monitor") is saved, \(what)", wrongMonitorAllowed: true) {
            startIdle([LAPTOP, other, g9of49], saved: saved); choose(preset); after(60); expectSetup("picked", mirror: [saved?.name == "Philips" ? "Philips" : "G9"]) } }
        for deep in [false, true] { other.deepMirror = deep; let used = other; scenario("another G9 preset picked with HiDPI on, \(what), and the other one is in use\(deep ? ", out of the display list" : "")", wrongMonitorAllowed: true) { start([LAPTOP, used, g9of49], bound: used); choose(otherPreset); after(60); expectSetup("picked", mirror: ["Philips"]) } }
        for leaves in [0.2, 1.4, 3] { scenario("a G9 preset picked with HiDPI off, \(what), and the G9 leaves \(leaves) s later for 6 s") { startIdle([LAPTOP, philips, g9of49], saved: g9of49); choose(preset); after(leaves); World.unplug("G9"); after(6); World.plug(g9of49); after(90); expectSetup("back"); expectG9Saved() } } }
    var wider = philips; wider.name = "wider"; wider.id = 33; wider.serial = 903; wider.widthInMM = 1199
    for list in [[LAPTOP, philips, wider], [LAPTOP, wider, philips]] { for saved in [nil, DELL] as [Display?] { scenario("a G9 preset picked with HiDPI off, no G9, \(saved == nil ? "no monitor" : "the Dell") is saved, two 32:9 monitors of another maker: \(list[1].name) is the first", wrongMonitorAllowed: true) {
        startIdle(list, saved: saved); choose(preset); after(60); expectSetup("picked", mirror: ["wider"]) } } }
    scenario("a G9 preset picked with HiDPI off, the Dell is saved, a 32:9 monitor of another maker is there, and macOS has not read the identity of the G9 yet", wrongMonitorAllowed: true) { startIdle([LAPTOP, DELL, unread, philips], saved: DELL); choose(preset); after(60); expectSetup("later", mirror: ["Philips"]) }
    scenario("a 32:9 monitor of another maker has a G9 preset, a second choice does not move it, and the way of the README does", wrongMonitorAllowed: true) { startIdle([LAPTOP, DELL, philips, G9], saved: DELL); World.unplug("G9"); after(2); choose(preset); after(9); World.plug(G9); after(60); expectSetup("without the G9", mirror: ["Philips"])
        choose(preset); after(60); expectSetup("picked again", mirror: ["Philips"]); World.unplug("Philips"); after(25); choose(preset); after(60); expectSetup("without the other one"); World.plug(philips); after(60); expectSetup("connected again"); expectG9Saved() }
    // 21:9 is another shape, for a monitor and for a preset.
    let wide = Display(id: 24, name: "34 inch", vendor: 0x1E6D, model: 0x5B09, serial: 77, width: 1720, height: 720, native: CGSize(width: 3440, height: 1440), rate: 100, widthInMM: 800), wide5K = Display(id: 25, name: "40 inch", vendor: 0x1E6D, model: 0x5B0A, serial: 78, width: 2560, height: 1080, native: CGSize(width: 5120, height: 2160), rate: 72, widthInMM: 930)
    for (saved, displays, picked, monitor) in [(DELL, [LAPTOP, DELL, wide], preset, "Dell"), (DELL, [LAPTOP, DELL, wide5K], preset, "Dell"), (wide, [LAPTOP, wide, G9], preset, "G9"), (wide5K, [LAPTOP, wide5K, G9], preset, "G9"), (DELL, [LAPTOP, DELL, G9], "uw34-2293x960", "Dell")] { for on in [true, false] {
        scenario("the \(saved.name) is saved, HiDPI is \(on ? "on" : "off"), there: \(displays.map { $0.name }), and the user picks \(picked)", wrongMonitorAllowed: true) { if on { start(displays, bound: saved) } else { startIdle(displays, saved: saved) }; choose(picked); after(60); expectSetup("picked", mirror: [monitor]) } } }
    scenario("two G9 presets for the Dell, one after the other", wrongMonitorAllowed: true) { startIdle([LAPTOP, DELL], saved: DELL); for p in [preset, otherPreset] { choose(p); after(60); expectSetup(p, mirror: ["Dell"]) } }
    for back in [1.0, 3, 20] { scenario("another preset picked with HiDPI on, the G9 is away for \(back + 0.5) s, and the Dell stays") { start([LAPTOP, DELL, G9]); World.unplug("G9"); after(0.5); choose(dellPreset); after(back); World.plug(G9); after(60); expectSetup("later") } }
    let noVendor = Display(id: 23, name: "no vendor", vendor: 0, model: 0, serial: 0)
    scenario("a preset picked with HiDPI off for a monitor without a vendor number, the LG is saved and away", wrongMonitorAllowed: true) { startIdle([LAPTOP, noVendor], saved: LG); choose(dellPreset); after(60); expectSetup("picked", mirror: ["no vendor"])
        World.unplug("no vendor"); after(60); World.plug(noVendor); after(60); expectSetup("connected again", mirror: ["no vendor"]) }
    scenario("a G9 preset picked with HiDPI off, the G9 is back, macOS has not read its identity yet, and the Dell stays") { startIdle([LAPTOP, DELL, G9], saved: G9); World.unplug("G9"); after(2); World.plug(unread); after(1); choose(preset); after(4); readIdentity(); after(90); expectSetup("later"); expectG9Saved() }
    // No monitor is there at the choice, and another one is saved. A G9 that comes before the setup starts gets a preset with its shape.
    for back in [0.3, 1.4] { scenario("a G9 preset picked with HiDPI off and without a monitor, the Dell is saved, the G9 comes \(back) s later") { startIdle([LAPTOP], saved: DELL); choose(preset); after(back); World.plug(G9); after(60); expectSetup("later"); expectG9Saved() } }
    // The same with a dock that brings a wider monitor too: a TV, or one of another maker with the shape of a G9.
    var wider32to9 = philips; wider32to9.widthInMM += 6
    for (first, second) in [(G9, tv), (tv, G9), (philips, tv), (tv, philips), (g9of49, wider32to9), (wider32to9, g9of49)] { for saved in [DELL, nil] as [Display?] { let mine = first.name == "TV" || second.name == "G9" ? second : first
        scenario("a G9 preset picked with HiDPI off and without a monitor, \(saved == nil ? "no monitor" : "the Dell") is saved, the \(first.name) comes 0.3 s later and the \(second.name) 0.8 s later", wrongMonitorAllowed: mine.name != "G9") {
            startIdle([LAPTOP], saved: saved); choose(preset); after(0.3); World.plug(first); after(0.5); World.plug(second); after(60); expectSetup("later", mirror: [mine.name]); expect(savedMonitor() == Int(mine.serial), "the saved monitor has the serial number \(savedMonitor())") } } }
    scenario("a G9 preset picked with HiDPI off, the 49-inch G9 is saved and away, a wider TV is there, and the 57-inch G9 comes 1 s later") { startIdle([LAPTOP, tv], saved: g9of49); choose(preset); after(1); World.plug(G9); after(60); expectSetup("later"); expect(savedMonitor() == 777 && settings.integer(forKey: "boundMonitorModel") == Int(G9.model), "another monitor is saved") }
    scenario("a preset for the Dell picked with HiDPI off and without a monitor, the Dell is saved, the G9 comes 1 s later and the Dell 30 s later", wrongMonitorAllowed: true) { startIdle([LAPTOP], saved: DELL); choose(dellPreset); after(1); World.plug(G9); after(30); expectIdle("with the G9")
        World.plug(DELL); after(60); expectSetup("with the Dell", mirror: ["Dell"]) }
    scenario("a G9 preset picked with HiDPI off, the Dell is saved, both are away, the G9 is back 1 s later and the Dell 2 s later") { startIdle([LAPTOP, DELL, G9], saved: DELL); World.unplug("G9", "Dell"); after(1); choose(preset); after(1); World.plug(G9); after(1)
        World.plug(DELL); after(60); expectSetup("later"); expectG9Saved() }
    scenario("a G9 preset picked with HiDPI off, the 49-inch G9 is saved, it and the Dell are away, and the Dell is back first") { startIdle([LAPTOP, DELL, g9of49], saved: g9of49); World.unplug("G9", "Dell"); after(1); choose(preset); after(4); World.plug(DELL); after(5)
        World.plug(g9of49); after(60); expectSetup("later"); expectG9Saved() }
    scenario("a preset picked with HiDPI off and without a monitor, the G9 comes 30 s later") { startIdle([LAPTOP], saved: nil); choose(preset); after(30); expectIdle("without a monitor"); World.plug(G9); after(60); expectSetup("later") }
    scenario("a preset picked with HiDPI off and without a monitor, the G9 is saved and the Dell comes first") { startIdle([LAPTOP], saved: G9); choose(preset); after(30); World.plug(DELL); after(60); expectIdle("with the Dell"); World.plug(G9); after(60); expectSetup("later") }
    // The app ends in the 1.5 seconds before the setup, or it restarts to remove an old virtual display. After that, only the saved monitor is known.
    for saved in [G9, nil] as [Display?] { for ends in [0.2, 0.9, 1.4, 2.5] { scenario("a preset picked with HiDPI off, \(saved == nil ? "no monitor" : "the G9") is saved: a crash \(ends) s later, and then only the Dell is there") { startIdle([LAPTOP, DELL, G9], saved: saved); choose(preset); after(ends)
        note("macOS", "a crash"); World.endApp(); World.unplug("G9"); after(3); World.startApp(); after(60); expectIdle("with the Dell"); World.plug(G9); after(60); expectSetup("back") } } }
    for saved in [G9, nil, LG] as [Display?] { for picked in [G9, DELL] { scenario("a preset picked with HiDPI off for the \(picked.name), an old virtual display is there, \(saved.map { "the " + $0.name } ?? "no monitor") is saved", wrongMonitorAllowed: true) { startIdle([LAPTOP, picked], saved: saved)
        World.displays.append(oldVirtual); choose(picked.name == "G9" ? preset : dellPreset); after(3); World.unplug("old virtual"); after(60); expectSetup("later", mirror: [picked.name]) } } }
    for auto in [true, false] { scenario("the mode of the monitor itself, picked with HiDPI off, and the G9 leaves 1 s later, Auto-Apply is \(auto ? "on" : "off")") { startIdle([LAPTOP, DELL, G9], saved: G9); settings.set(auto, forKey: "autoApplyOnConnect"); World.panelModes = []; choose(ownPreset)
        after(1); World.unplug("G9"); after(60); expect(!World.panelModes.contains("Dell"), "the Dell got the mode"); expectIdle("away") } }
    // The saved monitor from the start on, and after a change of its identity.
    scenario("the G9 is away for 1 s in a setup, macOS reads its identity after the mirror, and the G9 is connected again later") { startIdle([LAPTOP, G9], saved: G9); choose(preset); waitForTheVirtualDisplay(); World.unplug("G9"); after(1); World.plug(unread); after(3); readIdentity(); after(60)
        expectG9Saved(); World.unplug("G9"); after(60); World.plug(G9); after(60); expectSetup("connected again") }
    for how in ["the app starts again", "the G9 is connected again"] { scenario("the G9 leaves the display list in the mirror call, and \(how) later") { var g9 = G9; g9.deepMirror = true; World.leavesListInCall = true; startIdle([LAPTOP, g9], saved: G9); choose(preset); after(60); expectG9Saved()
        if how.hasPrefix("the app") { endTheApp(); World.startApp() } else { World.unplug("G9"); after(60); World.plug(g9) }; after(60); expectSetup("later") } }
    for (saved, text) in [(G9, "Waiting for the saved monitor..."), (nil, "Waiting for a monitor...")] as [(Display?, String)] { scenario("the small window after a choice without a monitor, \(saved == nil ? "none" : "the G9") is saved") { startIdle([LAPTOP], saved: saved); choose(preset); after(2)
        expect(World.window == text, "the window says \(World.window ?? "nothing")"); after(10); expect(World.window == nil, "it stays"); expectRow() } }
    scenario("no monitor is saved, the G9 leaves before its first mirror, and the Dell stays") { start([LAPTOP, DELL, G9], bound: nil, launch: false); World.startApp(); waitForTheVirtualDisplay(); World.unplug("G9"); after(60); expectIdle("with the Dell"); World.plug(G9); after(60); expectSetup("back") }
    scenario("a new G9 of the same model, and later it has another product ID on another cable") { start([LAPTOP, G9]); World.unplug("G9"); after(60); let new = moved(G9, id: 7, serial: 778); World.plug(new); after(60); expectSetup("new")
        World.unplug("G9"); after(60); World.plug(moved(new, id: 12, model: 0x9999)); after(60); expectSetup("another product ID") }
    // The app restarts 0.3 s after a choice. A restore that was about to start must not bring the old preset back.
    let aboutToRestore: [(String, (Double) -> Void)] = [
        ("the look 3 s after a wake without the virtual display", { early in start([LAPTOP, G9]); screensSleep(); after(600); quietly { World.displays.removeAll { $0.name == "virtual" }; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout() }; macWakes(); after(3 - early) }),
        ("the restore at the start of the app with an old virtual display", { early in start([LAPTOP, G9], launch: false); App.cleanupMarker = true; World.displays.append(oldVirtual); World.startApp(); after(2 - early) })]
    for (what, wait) in aboutToRestore { for early in [0.05, 0.25] {
        scenario("the user switches HiDPI off \(early) s before \(what)") { wait(early); World.app!.disableHiDPIAction(); after(3); World.displays.removeAll { $0.name == "old virtual" }; after(90)
            expect(settings.string(forKey: "lastActivePreset") == nil, "the preset is saved again"); expectIdle("later") }
        scenario("the user picks another preset \(early) s before \(what)") { wait(early); choose(otherPreset); after(3); World.displays.removeAll { $0.name == "old virtual" }; after(90)
            expect(settings.string(forKey: "lastActivePreset") == otherPreset, "the old preset is saved again"); expectSetup("later") } } }
}

/// Setups that fail or stop, the limits, and what starts the app again.
func failedSetupCases() {
    // macOS makes no virtual display.
    for times in [1, 2] { for how in ["the app starts", "the G9 is back after 60 s", "the user picks a preset", "the user picks a preset with HiDPI off", "the Mac wakes and the virtual display is gone"] {
        scenario("macOS makes no virtual display \(times) time(s): \(how)") { if how == "the app starts" { start([LAPTOP, G9], launch: false); World.creationFailures = times; World.startApp() } else { start([LAPTOP, G9], below) }
            if how.contains("60 s") { World.unplug("G9"); after(60); World.creationFailures = times; World.plug(G9) }
            if how.contains("picks") { if how.contains("off") { World.app!.disableHiDPIAction(); after(10) }; World.creationFailures = times; choose(otherPreset) }
            if how.contains("wakes") { screensSleep(); after(60); World.displays.removeAll { $0.name == "virtual" }; World.change("G9") { $0.mirrors = 0 }; World.creationFailures = times; macWakes() }
            after(120); expect(World.creationFailures == 0, "\(World.creationFailures) refusals to come"); expectSetup("later", how.contains("60 s") || how.contains("wakes") ? below : [:]) } } }
    for auto in [true, false] { scenario("macOS never makes a virtual display, Auto-Apply is \(auto ? "on" : "off")") { start([LAPTOP, G9], launch: false); settings.set(auto, forKey: "autoApplyOnConnect"); World.creationFailures = 1000; World.startApp(); after(3600)
        expect(World.creations == (auto ? 3 : 1), "\(World.creations) attempts in an hour"); expectIdle("an hour later"); let before = World.creations; World.unplug("G9"); after(4); World.plug(G9); after(600); expect(World.creations == before, "\(World.creations - before) attempts after a dropout of 4 s")
        World.creationFailures = 0; World.unplug("G9"); after(60); World.plug(G9); after(60); if auto { expectSetup("connected again") } else { expectIdle("connected again"); choose(preset); after(60); expectSetup("picked") } } }
    scenario("macOS never makes a virtual display, and the user picks a preset two times") { startIdle([LAPTOP, G9], saved: G9); World.creationFailures = 1000; for _ in 0..<2 { choose(preset); after(600) }; expect(World.creations == 6, "\(World.creations) attempts"); World.creationFailures = 0; choose(preset); after(60); expectSetup("later") }
    // Measured on an M4 Max with macOS 27.2.1: the app started while the screens slept, the virtual display of the last process was still there, and macOS made no new one.
    // At the wake, first a display without an identity shows up, and the G9 some seconds later.
    for sleep in [3.0, 20, 45, 600, 28800] { for back in [0.0, 5, 40] { for auto in [true, false] {
        scenario("the app starts while the screens sleep, they wake \(Int(sleep)) s later, the G9 is there \(Int(back)) s after that, Auto-Apply is \(auto ? "on" : "off")") { start([G9], launch: false); settings.set(auto, forKey: "autoApplyOnConnect")
            World.displays.append(oldVirtual); World.creationFailsWithOldOne = true; World.startApp(); after(10); expect(World.creations > 0, "no attempt yet"); after(sleep)
            expect(World.creations <= 3, "\(World.creations) attempts in the sleep")
            quietly { World.unplug("old virtual"); if back > 0 { World.unplug("G9"); World.plug(Display(id: 202, name: "no identity", vendor: 0x756E6B6E, model: 0x717, serial: 0, widthInMM: 677)) } }; screensWake()
            if back > 0 { World.notify("the wake"); after(back); quietly { World.unplug("no identity") }; World.plug(G9) }
            after(60); if auto || back < 40 { expectSetup("awake") } } } } }
    scenario("the mirror fails three times while the screens sleep, and works after the wake") { start([LAPTOP, G9], below); screensSleep(); World.mirrorFails = ["G9"]; World.unplug("G9"); after(600); World.app!.relaunchApp(); after(20); World.plug(G9); after(600)
        expect(World.mirrorAttempts <= 6, "\(World.mirrorAttempts) attempts"); World.mirrorFails = []; screensWake(); after(60); expectSetup("awake", below) }
    // In a sleep that the app knows, it makes one attempt.
    scenario("the G9 is connected again in a sleep of an hour, and macOS refuses each mirror until the wake") { start([LAPTOP, G9], below); World.unplug("G9"); after(60); screensSleep(); World.mirrorFails = ["G9"]; after(60); World.plug(G9); let before = World.creations; after(3600)
        expect(World.creations - before <= 1, "\(World.creations - before) setups in the sleep"); World.mirrorFails = []; let wake = Clock.now; screensWake(); after(60); expectMirror(after: wake, within: 15); expectSetup("awake", below) }
    for (what, act) in [("a preset is picked", { startIdle([LAPTOP, G9], saved: G9); choose(preset) }), ("the app starts", { start([LAPTOP, G9], launch: false); World.startApp(); after(2) })] as [(String, () -> Void)] {
        scenario("\(what), the screens sleep 0.5 s later, and macOS makes no virtual display in the sleep") { act(); after(0.5); screensSleep(); World.creationFailures = 100_000; let before = World.creations; after(3600)
            expect(World.creations - before <= 1, "\(World.creations - before) setups in the sleep"); World.creationFailures = 0; let wake = Clock.now; screensWake(); after(60); expectMirror(after: wake, within: 15); expectSetup("awake") } }
    scenario("the app starts in a sleep, two setups fail in it, and two more after the wake") { start([G9], launch: false); World.displays.append(oldVirtual); World.creationFailsWithOldOne = true; World.startApp(); for _ in 0..<600 where World.creations < 2 { after(0.1) }; after(1)
        quietly { World.unplug("old virtual") }; World.creationFailures = 2; screensWake(); after(150); expectSetup("awake") }
    scenario("a game ends, and after it the mirror never works") { start([LAPTOP, G9], launch: false); World.change("laptop") { $0.captured = true }; World.mirrorFails = ["G9"]; World.startApp(); after(120); World.change("laptop") { $0.captured = false }; after(3600)
        expect(World.mirrorAttempts == 3, "\(World.mirrorAttempts) attempts in an hour"); expectIdle("later") }

    // The monitor goes away in the 3 seconds before the mirror. That is no fault of the setup.
    for times in 1...5 { for away in [4.0, 20] { for second in [false, true] { scenario("the G9 leaves before the mirror for \(Int(away)) s, \(times) time(s) in a row\(second ? ", the Dell stays" : "")") { start(second ? [LAPTOP, DELL, G9] : [LAPTOP, G9], launch: false); World.startApp()
        for _ in 0..<times { waitForTheVirtualDisplay(); World.unplug("G9"); after(away); World.plug(G9) }; after(60); expectSetup("back") } } } }
    scenario("the G9 leaves before the mirror three times, and then macOS refuses two mirrors") { start([LAPTOP, G9], launch: false); World.startApp(); for _ in 0..<3 { waitForTheVirtualDisplay(); World.unplug("G9"); after(4); World.plug(G9) }
        World.mirrorFailures = 2; after(150); expectSetup("later") }
    for away in [2.6, 4, 8, 20, 60] { scenario("each new virtual display takes the G9 away for \(away) s, and later it does not") { start([LAPTOP, G9], launch: false); World.creationTakesMonitorAway = away; World.startApp(); after(1800)
        expect(World.creations == 6, "\(World.creations) setups in 30 minutes"); expectIdle("later"); World.creationTakesMonitorAway = 0; World.unplug("G9"); after(60); World.plug(G9); after(60); expectSetup("connected again") } }
    // The app has given up. A new connection is a new start, and nothing else is.
    scenario("the mirror fails for an hour, then the G9 is connected again") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(3600); expect(World.mirrorAttempts <= 3, "\(World.mirrorAttempts) attempts"); expectIdle("later")
        World.mirrorFails = []; World.unplug("G9"); after(60); World.plug(G9); after(60); expectSetup("connected again") }
    scenario("the mirror never works, and the G9 is connected again each hour of a day") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); for _ in 0..<24 { World.unplug("G9"); after(60); World.plug(G9); after(3600) }
        expect(World.mirrorAttempts == 12, "\(World.mirrorAttempts) attempts in a day"); expectIdle("later") }
    // A failed mirror can also take the monitor away itself. That looks like a new connection, so there is a limit for those too.
    for away in [2.0, 5, 10, 13, 20, 45, 120] { scenario("the mirror never works, and each attempt takes the G9 away for \(Int(away)) s") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.failureTakesMonitorAway = away; World.startApp(); after(3600)
        expect(World.creations <= 12, "\(World.creations) setups in an hour"); expectIdle("an hour later"); let before = World.creations; after(3600); expect(World.creations == before, "\(World.creations - before) setups in the second hour")
        World.mirrorFails = []; choose(preset); after(60); expectSetup("picked") } }
    scenario("macOS makes no virtual display eleven times, and the G9 is connected again three times") { start([LAPTOP, G9], launch: false); World.creationFailures = 11; World.startApp(); after(300); for _ in 0..<3 { World.unplug("G9"); after(60); World.plug(G9); after(300) }; expectSetup("later") }
    scenario("the mirror never works, also after four new connections and a choice of the user, and then a new connection helps") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); for _ in 0..<4 { World.unplug("G9"); after(60); World.plug(G9); after(600) }
        choose(preset); after(600); expect(World.mirrorAttempts == 15, "\(World.mirrorAttempts) attempts"); World.mirrorFails = []; World.unplug("G9"); after(60); World.plug(G9); after(60); expectSetup("connected again") }
    // The user does what the README says, also right after the message, and the look each 30 seconds is not at the same time.
    for wait in [1.0, 6, 11, 21, 600] { for away in [14.0, 25, 60] { scenario("the app gave up, \(Int(wait)) s later the G9 is disconnected for \(Int(away)) s, and then the mirror works") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); waitFor("Use menu to apply manually")
        after(wait); World.unplug("G9"); World.mirrorFails = []; after(away); World.plug(G9); after(20); expectSetup("connected again") } } }
    scenario("the app gave up, and the G9 is away for a minute without a display change") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); World.mirrorFails = []; quietly { World.unplug("G9") }; after(60); quietly { World.plug(G9) }; after(60); expectSetup("connected again") }
    scenario("the app gave up, and the dark G9 leaves the display list in each of 8 sleeps") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); for _ in 0..<8 { screensSleep(); World.unplug("G9"); after(1800); screensWake(); after(6); World.plug(G9); after(600) }
        expect(World.mirrorAttempts == 3, "\(World.mirrorAttempts) attempts"); expectIdle("later") }
    scenario("the app gave up, and the G9 leaves the display list 3 s before the note of the sleep") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); let before = World.creations
        World.unplug("G9"); after(3); screensSleep(); after(1800); screensWake(); after(6); World.plug(G9); after(600); expect(World.creations == before, "\(World.creations - before) setups after the sleep") }
    scenario("the app gave up, the G9 leaves the display list in a sleep, and it is off for 50 s after the wake") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); World.mirrorFails = []; screensSleep(); World.unplug("G9"); after(1800); screensWake(); after(50); World.plug(G9); after(20)
        expectSetup("connected") }
    // The menu has the row "Disable HiDPI" as long as the preset can come back.
    scenario("the mirror never works, the G9 is connected again five times, and then the user switches HiDPI off") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); for _ in 0..<5 { World.unplug("G9"); after(60); World.plug(G9); after(600) }
        expect(World.mirrorAttempts <= 12, "\(World.mirrorAttempts) attempts"); expectRow(); World.mirrorFails = []; World.app!.disableHiDPIAction(); expect(!World.app!.savedPresetIsOff(), "the row is still there")
        World.unplug("G9"); after(60); World.plug(G9); after(120); expectIdle("connected again") }
    scenario("the app gave up, the G9 is off for a minute, and the user switches HiDPI off in that time") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); expectRow(); World.unplug("G9"); after(60); expectRow()
        World.app!.disableHiDPIAction(); World.mirrorFails = []; World.plug(G9); after(60); expectIdle("connected again") }
    scenario("the G9 is disconnected for a minute, and the user switches HiDPI off in that time") { start([LAPTOP, G9]); World.unplug("G9"); after(60); expectRow(); World.app!.disableHiDPIAction(); after(10); World.plug(G9); after(60); expectIdle("connected again") }
    // The menu was open before the setup started, so the row is still in it.
    for later in [0.5, 1, 3, 4] { scenario("a game ends, the preset that waited is set up, and the user switches HiDPI off \(later) s later") { startIdle([LAPTOP, G9], saved: G9); World.change("laptop") { $0.captured = true }; choose(preset); after(60); expectRow(); World.change("laptop") { $0.captured = false }
        waitFor(">>> Auto-restoring"); after(later); expect(!World.app!.savedPresetIsOff(), "the row is there in the setup"); World.app!.disableHiDPIAction(); after(60); expectIdle("later"); expect(World.window == nil, "the small window is still there") } }
    // No monitor was ever saved, so each one will do. But one has to be there.
    scenario("no monitor is saved, a preset waits for a game, the G9 comes and goes in the game, and the game ends") { startIdle([LAPTOP], saved: nil); choose(preset); after(30); World.change("laptop") { $0.captured = true }; after(20); World.plug(G9); after(60); World.unplug("G9"); after(60)
        World.change("laptop") { $0.captured = false }; after(60); let before = World.windows; after(3600); expect(World.windows == before, "the small window came \(World.windows - before) times in an hour without a monitor"); World.plug(G9); after(90); expectSetup("connected") }
    // Each new start of the count can fail two times again.
    scenario("macOS refuses three mirrors, and later two more: a choice, a new connection, a wake of the Mac, a crash") { start([LAPTOP, G9])
        for (what, act) in [("a choice", { choose(preset) }), ("a new connection", { World.unplug("G9"); after(60); World.plug(G9) }), ("a wake of the Mac", { screensSleep(); after(60); macWakes() }), ("a crash", { crash() })] as [(String, () -> Void)] {
            World.mirrorFailures = 3; World.app!.relaunchApp(); after(150); expectIdle("before \(what)"); World.mirrorFailures = 2; act(); after(150); expectSetup(what) } }
    scenario("macOS refuses two mirrors, the third setup is good, and later the virtual display goes away and macOS refuses two more") { start([LAPTOP, G9], launch: false); World.mirrorFailures = 2; World.startApp(); after(120); expectSetup("start"); after(600)
        World.mirrorFailures = 2; quietly { World.displays.removeAll { $0.name == "virtual" }; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout() }; after(180); expectSetup("later") }
    scenario("each new virtual display takes the G9 away six times, and one more time after a new connection") { start([LAPTOP, G9], launch: false); World.creationTakesMonitorAway = 4; World.startApp(); after(1800); expectIdle("later")
        World.unplug("G9"); after(60); World.plug(G9); waitForTheVirtualDisplay(); World.creationTakesMonitorAway = 0; after(120); expectSetup("connected again") }
    scenario("the mirror never works, and the screens sleep each hour of a day") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); for _ in 0..<24 { screensSleep(); after(600); screensWake(); after(3000) }
        expect(World.mirrorAttempts <= 3, "\(World.mirrorAttempts) attempts in a day"); expectIdle("later") }
    scenario("the mirror never works, and the G9 drops out for 3 s each 10 minutes") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); for _ in 0..<24 { World.unplug("G9"); after(3); World.plug(G9); after(600) }
        expect(World.mirrorAttempts <= 3, "\(World.mirrorAttempts) attempts"); expectIdle("later") }
    for auto in [true, false] { for (what, act) in [("a sleep of the Mac", { screensSleep(); after(60); macWakes() }), ("the next log in", { endTheApp(); World.startApp() })] as [(String, () -> Void)] { scenario("the mirror never works, also after five new connections, Auto-Apply is \(auto ? "on" : "off"), and then \(what)") {
        start([LAPTOP, G9], launch: false); settings.set(auto, forKey: "autoApplyOnConnect"); World.mirrorFails = ["G9"]; World.startApp(); after(600); for _ in 0..<5 { World.unplug("G9"); after(60); World.plug(G9); after(600) }
        expect(World.mirrorAttempts == (auto ? 12 : 1), "\(World.mirrorAttempts) attempts"); let before = World.mirrorAttempts; act(); after(600); expect(World.mirrorAttempts - before == (auto ? 3 : 1), "\(World.mirrorAttempts - before) attempts after it"); expectIdle("later") } } }
    scenario("the mirror fails three times, the user switches HiDPI off, and the G9 is connected again") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); World.mirrorFails = []; World.app!.disableHiDPIAction(); after(60)
        World.unplug("G9"); after(60); World.plug(G9); after(120); expectIdle("connected again") }
    scenario("the mirror fails three times, and another monitor comes and goes") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); let before = World.mirrorAttempts; World.plug(DELL); after(60); World.unplug("Dell"); after(120)
        expect(World.mirrorAttempts == before, "\(World.mirrorAttempts - before) attempts"); expectIdle("later") }
    scenario("the mirror fails three times, the G9 is replaced by the Dell, and comes back later") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); World.mirrorFails = []; World.unplug("G9"); after(5); World.plug(DELL); after(600); expectIdle("with the Dell")
        World.unplug("Dell"); World.plug(G9); after(60); expectSetup("back") }
    // The count of an earlier run of the app, or of the time before a sleep, says nothing about a monitor that comes now.
    scenario("the app starts after three failed setups of its last run, and the G9 comes later") { start([LAPTOP], launch: false); settings.set(3, forKey: "consecutiveMirrorFailures"); World.startApp(); after(60); World.plug(G9); after(60); expectSetup("connected") }
    for refused in [1, 2] { for (what, act) in [("virtual display", { World.creationFailures = refused }), ("mirror", { World.mirrorFailures = refused })] as [(String, () -> Void)] { for count in [2, 3] {
        scenario("the app starts after \(count) failed setups of its last run, and macOS refuses one \(what) \(refused) time(s)") { start([LAPTOP, G9], launch: false); settings.set(count, forKey: "consecutiveMirrorFailures"); act(); World.startApp(); after(120); expectSetup("later") } } } }
    for told in [true, false] { scenario("the app starts after three failed setups of its last run, and the G9 leaves 1 s later for a minute\(told ? "" : ", and nobody is told that it is back")") { start([LAPTOP, G9], launch: false); settings.set(3, forKey: "consecutiveMirrorFailures"); World.startApp(); after(1)
        World.unplug("G9"); after(60); if told { World.plug(G9) } else { quietly { World.plug(G9) } }; after(50); expectSetup("back") } }
    scenario("the app starts after two failed setups of its last run, with the Dell, the G9 comes, and macOS refuses one mirror") { start([LAPTOP, DELL], launch: false); settings.set(2, forKey: "consecutiveMirrorFailures"); World.startApp(); after(60); World.mirrorFailures = 1; World.plug(G9); after(120); expectSetup("connected") }
    scenario("the app starts after three failed setups of its last run, with the Dell, and the G9 comes later") { start([LAPTOP, DELL], launch: false); settings.set(3, forKey: "consecutiveMirrorFailures"); World.startApp(); after(60); World.plug(G9); after(60); expectSetup("connected") }
    scenario("the mirror fails three times, then the Mac sleeps, and the G9 needs 30 s after the wake") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); World.mirrorFails = []; screensSleep(); World.unplug("G9"); after(600); macWakes(); after(30); World.plug(G9); after(60); expectSetup("awake") }
    for auto in [true, false] { scenario("a crash after three failed setups, Auto-Restore After Crash is off, Auto-Apply is \(auto ? "on" : "off"), and the G9 is connected again") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); World.mirrorFails = []
        settings.set(false, forKey: "autoRestoreOnCrash"); settings.set(auto, forKey: "autoApplyOnConnect"); note("macOS", "a crash"); World.endApp(); World.startApp(); after(60); World.unplug("G9"); after(60); World.plug(G9); after(120); expectIdle("connected again") } }
}

/// Auto-Apply on Reconnect is off. A preset that waits for another app or for the wake still comes back, and a disconnect ends it.
func autoApplyOffCases() {
    func off() { settings.set(false, forKey: "autoApplyOnConnect") }
    let waits: [(String, () -> Void)] = [
        ("a game ends that was there at the start", { start([LAPTOP, G9], launch: false); off(); World.change("laptop") { $0.captured = true }; World.startApp(); after(50); expectIdle("in the game"); expectRow(); World.change("laptop") { $0.captured = false } }),
        ("a game ends that was there at the choice", { startIdle([LAPTOP, G9], saved: G9); off(); World.change("G9") { $0.captured = true }; choose(preset); after(50); expectIdle("in the game"); World.change("G9") { $0.captured = false } }),
        ("the screens wake after a start in the sleep", { start([G9], launch: false); off(); World.displays.append(oldVirtual); World.creationFailsWithOldOne = true; World.startApp(); after(60); quietly { World.unplug("old virtual") }; screensWake() })]
    for (what, end) in waits { for leaves in [0.3, 1.4, 1.7, 4.4] { for away in [3.0, 8, 20] {
        scenario("Auto-Apply is off, \(what), and the G9 leaves \(leaves) s after the start of the restore for \(Int(away)) s") { end(); waitFor(">>> Auto-restoring preset"); after(leaves); World.unplug("G9"); after(away); World.plug(G9); after(120); expectSetup("later") } } }
        for leaves in [0.7, 2.5] { scenario("Auto-Apply is off, \(what), and the G9 is disconnected \(leaves) s after the start of the restore for an hour") { end(); waitFor(">>> Auto-restoring preset"); after(leaves); World.unplug("G9"); after(3600); World.plug(G9); after(120); expectIdle("connected again") } }
        for (fault, limit, set) in [("macOS makes no virtual display", 3, { World.creationFailures = 1000 }), ("the mirror never works", 3, { World.mirrorFails = ["G9"] }), ("each new virtual display takes the G9 away", 6, { World.creationTakesMonitorAway = 5 })] as [(String, Int, () -> Void)] {
            scenario("Auto-Apply is off, \(what), and then \(fault)") { end(); set(); let before = World.creations; after(3600); expect(World.creations - before == limit, "\(World.creations - before) attempts in an hour"); expectIdle("an hour later") } } }
    scenario("Auto-Apply is off, the app starts in a sleep, the G9 needs 65 s after the wake, and it leaves 1 s after the start of the restore for 31 s") { waits[2].1(); World.unplug("G9"); after(65); World.plug(G9); waitFor(">>> Auto-restoring preset"); after(1)
        World.unplug("G9"); after(31); World.plug(G9); after(60); expectSetup("later") }
    scenario("Auto-Apply is off, a game ends, macOS makes no virtual display one time, and the user logs out and in") { waits[0].1(); World.creationFailures = 1; for _ in 0..<600 where World.creationFailures > 0 { after(0.1) }; after(5); endTheApp(); World.startApp(); after(60); expectSetup("later") }
    scenario("Auto-Apply is off, a preset waits for a game, and the screens sleep for 10 minutes without the G9") { startIdle([LAPTOP, G9], saved: G9); off(); quietly { World.change("G9") { $0.captured = true } }; choose(preset); after(20)
        screensSleep(); quietly { World.unplug("G9") }; after(600); screensWake(); after(4); World.plug(G9); after(75); expectSetup("awake") }
    scenario("Auto-Apply is off, a preset waits for a game, and the user picks another one") { startIdle([LAPTOP, G9], saved: G9); off(); World.change("G9") { $0.captured = true }; choose(preset); after(50); World.change("G9") { $0.captured = false }; choose(otherPreset); after(1)
        World.unplug("G9"); after(5); World.plug(G9); after(120); expectIdle("later") }     // the new choice waits for nothing
    scenario("Auto-Apply is off, no G9 when the preset is wanted, and it is there at the next log in") { start([LAPTOP], launch: false); off(); World.startApp(); after(60); endTheApp(); quietly { World.plug(G9) }; World.startApp(); after(60); expectSetup("no G9 at the start")
        World.app!.disableHiDPIAction(); after(20); choose(preset); after(1); World.unplug("G9"); after(60); endTheApp(); quietly { World.plug(G9) }; World.startApp(); after(60); expectSetup("no G9 after the choice") }
    // The user switches the option on while the preset is off, because its monitor is not there.
    for (what, act) in [("the app starts without the G9", { start([LAPTOP], launch: false); off(); World.startApp() }), ("a preset is picked without the G9", { startIdle([LAPTOP], saved: G9); off(); choose(preset) }),
                        ("the G9 leaves 1 s after the choice", { startIdle([LAPTOP, G9], saved: G9); off(); choose(preset); after(1); World.unplug("G9") }), ("the G9 leaves while the preset is on", { start([LAPTOP, G9]); off(); World.unplug("G9") })] as [(String, () -> Void)] {
        scenario("Auto-Apply is off, \(what), the option goes on, and the G9 comes") { act(); after(60); toggleAutoApply(); after(60); World.plug(G9); after(60); expectSetup("connected") } }
    scenario("Auto-Apply is off, no monitor is saved, a preset is picked without one, the option goes on, and the G9 comes") { startIdle([LAPTOP], saved: nil); off(); choose(preset); after(60); toggleAutoApply(); after(60); World.plug(G9); after(60); expectSetup("connected") }
    // The G9 is there without its preset. The option alone does nothing, and the next connection brings the preset back.
    for (what, act) in [("the G9 was away for a minute", { start([LAPTOP, G9]); off(); World.unplug("G9"); after(60); World.plug(G9) }), ("a setup failed", { startIdle([LAPTOP, G9], saved: G9); off(); World.creationFailures = 1; choose(preset) }),
                        ("a setup failed, and the G9 was away for a minute", { startIdle([LAPTOP, G9], saved: G9); off(); World.mirrorFailures = 1; choose(preset); after(60); World.unplug("G9"); after(60); World.plug(G9) })] as [(String, () -> Void)] {
        scenario("Auto-Apply is off, \(what), and the option goes on with the G9 there") { act(); after(60); expectIdle("the option is off"); let before = World.creations; toggleAutoApply(); after(120); expectIdle("the option alone"); World.unplug("G9"); after(8); World.plug(G9); after(120)
            expectIdle("after a dropout"); expect(World.creations == before, "\(World.creations - before) setups"); World.unplug("G9"); after(60); World.plug(G9); after(60); expectSetup("connected again") } }
    scenario("the app gave up, the option goes off while the G9 is away for a minute, and later it goes on with the G9 there") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600); World.mirrorFails = []; World.unplug("G9"); after(5)
        toggleAutoApply(); after(60); World.plug(G9); after(60); toggleAutoApply(); after(120); expectIdle("the option alone"); World.unplug("G9"); after(60); World.plug(G9); after(60); expectSetup("connected again") }
    // The switch is a choice of the user, so the limit of three new connections starts again too.
    for connections in [0, 3, 5] { scenario("the mirror never works, also after \(connections) new connections, then it works, the option goes off and on with the G9 there, and the G9 is connected again") { start([LAPTOP, G9], launch: false); World.mirrorFails = ["G9"]; World.startApp(); after(600)
        for _ in 0..<connections { World.unplug("G9"); after(60); World.plug(G9); after(600) }; World.mirrorFails = []; toggleAutoApply(); after(20); toggleAutoApply(); after(60); expectIdle("the option alone"); World.unplug("G9"); after(60); World.plug(G9); after(60); expectSetup("connected again") } }
    // The option goes on in the 2 seconds between the start of the app and its restore. The setup that runs then does not wait for a new connection.
    for gone in [false, true] { scenario("Auto-Apply goes on 1 s after the start of the app, and the Mac wakes in the setup without a note of its sleep, the G9 \(gone ? "is gone" : "stays")") { start([LAPTOP, G9], launch: false); off(); World.startApp(); after(1); toggleAutoApply(); after(3.2)
        let made = World.creations; if gone { World.unplug("G9") }; after(0.5); macWakes(); after(90); if gone { expectIdle("later") } else { expectSetup("later"); expect(World.creations == made, "\(World.creations - made) more virtual displays") } } }
    scenario("Auto-Apply goes on 1.5 s after the start of the app, the screens wake in the setup without a note of their sleep, the Dell comes, and the user switches HiDPI off") { start([LAPTOP, G9], launch: false); off(); World.startApp(); after(1.5); toggleAutoApply(); after(4); screensWake()
        after(0.5); World.plug(DELL); after(1.9); World.app!.disableHiDPIAction(); after(60); expectIdle("later"); expect(settings.string(forKey: "lastActivePreset") == nil, "a preset is saved again") }
    scenario("Auto-Apply is off, the app starts without the G9, and it is there when the app restarts itself") { start([LAPTOP], launch: false); off(); World.startApp(); after(60); quietly { World.plug(G9) }; World.app!.relaunchApp(); after(60); expectSetup("after the restart") }
    for (saved, text) in [(G9, "Could not find the saved monitor"), (nil, "Could not find a monitor")] as [(Display?, String)] { scenario("Auto-Apply is off, the small window after a choice without a monitor, \(saved == nil ? "none" : "the G9") is saved") { startIdle([LAPTOP], saved: saved); off(); choose(preset); after(2)
        expect(World.window == text, "the window says \(World.window ?? "nothing")"); after(10); expect(World.window == nil, "it stays"); expectRow() } }
    scenario("Auto-Apply is off, the small window when a game ends and the G9 leaves in the restore") { waits[0].1(); waitFor(">>> Auto-restoring preset"); after(0.7); World.unplug("G9"); after(1); expect(World.window == "Waiting for the saved monitor...", "the window says \(World.window ?? "nothing")")
        after(10); World.plug(G9); after(90); expectSetup("later") }
    scenario("Auto-Apply is off, the G9 is disconnected, and it is back while the app restarts for that") { start([LAPTOP, G9]); off(); World.unplug("G9"); for _ in 0..<600 where World.app != nil { after(0.1) }; expect(World.app == nil, "no restart"); quietly { World.plug(G9) }; after(90); expectIdle("later") }
    scenario("Auto-Apply is off, a game ended and its preset is on, the virtual display goes away, and macOS makes no new one") { waits[0].1(); after(60); expectSetup("after the game"); let before = World.creations; World.creationFailures = 1000
        quietly { World.displays.removeAll { $0.name == "virtual" }; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout() }; after(3600); expect(World.creations - before == 1, "\(World.creations - before) attempts in an hour"); expectIdle("an hour later") }
    // The app forgets nothing while the option is off, and a sleep is no new connection.
    scenario("Auto-Apply is off, the app starts in a sleep, macOS makes no virtual display, and the dark G9 is out of the list for a minute") { start([LAPTOP, G9], launch: false); off(); World.creationFailures = 1000; World.startApp(); after(90)
        quietly { World.unplug("G9") }; after(60); quietly { World.plug(G9) }; after(5); World.creationFailures = 0; screensWake(); after(60); expectSetup("awake") }
    scenario("Auto-Apply is off, a setup failed, the G9 was away for 10 minutes, and the screens sleep later") { startIdle([LAPTOP, G9], saved: G9); off(); World.mirrorFailures = 1; choose(preset); after(200); World.unplug("G9"); after(600); World.plug(G9); after(3600)
        screensSleep(); after(60); screensWake(); after(120); expectIdle("awake") }
    // The next log in brings the preset back, also when the G9 was away at the log out. A reconnect does not.
    for (what, end) in [("a log out", { endTheApp() }), ("a crash", { World.endApp(); after(3) })] as [(String, () -> Void)] { for away in [14.0, 60, 3600] {
        scenario("Auto-Apply is off, the G9 is away for \(Int(away)) s, then \(what), and it is there when the app starts") { start([LAPTOP, G9], below); off(); World.unplug("G9"); after(away); while World.app == nil { after(1) }; end(); quietly { World.plug(G9) }; World.startApp(); after(60); expectSetup("after the start") } } }
    scenario("Auto-Apply is off, a log in without the G9, and the G9 comes later") { start([LAPTOP, G9]); off(); World.unplug("G9"); after(60); endTheApp(); World.startApp(); after(90); World.plug(G9); after(90); expectIdle("connected") }
    scenario("Auto-Apply is off, the user has switched HiDPI off, the option goes on, and the G9 is connected again") { start([LAPTOP, G9]); off(); World.app!.disableHiDPIAction(); World.unplug("G9"); after(60); toggleAutoApply(); after(60)
        World.plug(G9); after(120); expectIdle("connected") }
}

/// The preset is on, and the mirror ends.
func endedMirrorCases() {
    // The mirror ends, and macOS does not report a display change.
    for (what, act) in [("the displays stay the same", {}), ("the Dell comes", { World.plug(DELL) }), ("the Dell goes", { World.unplug("Dell") })] as [(String, () -> Void)] { for main in ["laptop", "G9"] {
        scenario("the mirror ends without a display change, \(what), main display \(main)") { let dell = what.contains("goes"); start(dell ? [LAPTOP, DELL, G9] : [LAPTOP, G9], dell ? left : below, main: main); let id = World.app!.currentVirtualID, end = Clock.now
            quietly { World.change("G9") { $0.mirrors = 0 }; act(); World.macOSLayout() }; after(90); expectMirror(after: end, within: 35); expectSetup("later", what.contains("Dell") ? [:] : below, main: what.contains("Dell") ? nil : main); expect(World.app!.currentVirtualID == id, "a new virtual display")
            expect(World.starts == 1, "\(World.starts) starts") } } }
    scenario("the mirror ends without a display change while the screens sleep") { start([LAPTOP, G9], below); let id = World.app!.currentVirtualID; screensSleep(); quietly { World.change("G9") { $0.mirrors = 0 }; World.macOSLayout() }; let before = World.mirrorAttempts; after(600)
        expect(World.mirrorAttempts == before, "\(World.mirrorAttempts - before) attempts in the sleep"); screensWake(); after(60); expectSetup("awake", below); expect(World.app!.currentVirtualID == id, "a new virtual display") }
    scenario("the mirror ends without a display change, and a game has the G9 for 10 minutes") { start([LAPTOP, G9], below, main: "laptop"); quietly { World.change("G9") { $0.mirrors = 0; $0.captured = true } }; let before = World.mirrorAttempts; after(600)
        expect(World.mirrorAttempts == before, "\(World.mirrorAttempts - before) attempts"); quietly { World.change("G9") { $0.captured = false } }; after(60); expectSetup("after the game", below, main: "laptop") }
    // Measured with a replay of PowerPoint's calls on a 57" G9: macOS says yes to the mirror, and the monitor stays out of it until the other app ends.
    for told in [true, false] { for minutes in [1.0, 5, 60] { scenario("another app keeps the G9 out of the mirror for \(Int(minutes)) min\(told ? "" : ", without a display change at its start and its end")") { start([LAPTOP, G9], below, main: "laptop"); let id = World.app!.currentVirtualID
        func show(_ on: Bool) { World.heldOutOfMirror = on ? ["G9"] : []; World.change("G9") { $0.mirrors = 0; $0.sizeOfOtherApp = on ? (1920, 1080) : nil }; World.macOSLayout(); World.notify("the show \(on ? "starts" : "ends")") }
        let before = logLines.filter { $0.contains("is accepted, and nothing changes") }.count; if told { show(true) } else { quietly { show(true) } }; after(60 * minutes)
        let tries = logLines.filter { $0.contains("is accepted, and nothing changes") }.count - before; expect(tries <= 22, "\(tries) attempts in \(Int(minutes)) min"); let end = Clock.now
        if told { show(false) } else { quietly { show(false) } }; after(300); expectMirror(after: end, within: told ? 2 : 245); expectSetup("after the show", below, main: "laptop"); expect(World.app!.currentVirtualID == id, "a new virtual display") } } }
    scenario("the mirror ends without a display change, and macOS refuses it for an hour") { start([LAPTOP, G9], below); let id = World.app!.currentVirtualID, before = World.mirrorAttempts; World.mirrorFails = ["G9"]; quietly { World.change("G9") { $0.mirrors = 0 }; World.macOSLayout() }; after(3600)
        expect(World.mirrorAttempts - before <= 20, "\(World.mirrorAttempts - before) attempts"); World.mirrorFails = []; after(270); expectSetup("later", below); expect(World.app!.currentVirtualID == id, "a new virtual display") }
    scenario("the mirror ends without a display change, and macOS refuses it: attempts after 30 s, 1, 2 and 4 minutes, and then each 4 minutes") { start([LAPTOP, G9], below); World.mirrorFails = ["G9"]; quietly { World.change("G9") { $0.mirrors = 0 }; World.macOSLayout() }
        let end = Clock.now, wanted = [0.5, 1, 2, 4, 8, 12, 16]; var times: [Double] = [], n = World.mirrorAttempts; while Clock.now - end < 1000 { after(0.5); if World.mirrorAttempts > n { n = World.mirrorAttempts; times.append(Clock.now - end) } }
        expect(times.count == wanted.count && zip(times, wanted).allSatisfy { $0 > 60 * $1 - 31 && $0 < 60 * $1 + 5 }, "attempts after \(times.map { Int($0) }) s") }
    for told in [true, false] { scenario("another app keeps the G9 out of the mirror for 5 min, and then macOS puts the mirror back itself\(told ? "" : ", without a display change")") { start([LAPTOP, G9], below, main: "laptop"); World.heldOutOfMirror = ["G9"]
        World.change("G9") { $0.mirrors = 0; $0.sizeOfOtherApp = (1920, 1080) }; World.macOSLayout(); World.notify("the show starts"); after(300)
        let end = { World.heldOutOfMirror = []; let id = World.named("virtual")!.id; World.change("G9") { $0.sizeOfOtherApp = nil; $0.mirrors = id }; World.macOSLayout(); World.notify("the show ends") }
        if told { end() } else { quietly(end) }; after(35); expectSetup("35 s after the show", below, main: "laptop") } }
    scenario("another app keeps the G9 out of the mirror for 14 s, with a display change each 2 s") { start([LAPTOP, G9], below); World.heldOutOfMirror = ["G9"]; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout(); World.notify("the show starts"); for _ in 0..<7 { after(2); World.notify("a change in the show") }
        World.heldOutOfMirror = []; let end = Clock.now; World.notify("the show ends"); after(60); expectMirror(after: end, within: 3); expectSetup("after the show", below) }
    scenario("the mirror ends 8 s before a look, and macOS refuses five attempts") { start([LAPTOP, G9], below); after(22); World.refusalsAreChanges = true; World.mirrorFailures = 5; let end = Clock.now; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout(); World.notify("the mirror ends"); after(60)
        expectMirror(after: end, within: 10); expectSetup("later", below) }
    // macOS accepts each mirror, and ends it a moment later. Not seen with this version. The app must not try all the time.
    for lasts in [0.7, 1, 2] { for told in [true, false] { scenario("each mirror ends \(lasts) s after its start\(told ? "" : ", without a display change")") { start([LAPTOP, G9], below); let before = World.mirrorAttempts; World.mirrorLasts = lasts; World.mirrorEndIsTold = told
        World.change("G9") { $0.mirrors = 0 }; World.macOSLayout(); World.notify("the mirror ends"); after(3600); expect(World.mirrorAttempts - before <= 620, "\(World.mirrorAttempts - before) attempts in an hour"); World.mirrorLasts = 0; after(300); expectSetup("later", below) } } }
    scenario("the virtual display goes away without a display change") { start([LAPTOP, G9], below); let id = World.app!.currentVirtualID; quietly { World.displays.removeAll { $0.id == id }; World.change("G9") { $0.mirrors = 0 }; World.macOSLayout() }; after(60); expectSetup("later", below); expect(World.app!.currentVirtualID != id, "the old virtual display") }
    scenario("the G9 has a new display ID without a display change, and it is in the mirror") { start([LAPTOP, G9], below); let id = World.app!.currentVirtualID; quietly { World.unplug("G9"); World.plug(moved(G9, id: 8), mirrorBack: true) }; after(60); expectSetup("later", below); expect(World.app!.currentVirtualID == id, "a new virtual display") }
}

func arrangementCases() {
    // One display next to the G9. Four settings: who is the main display, and "Keep External as Main Display".
    for (main, keep) in [("laptop", false), ("G9", false), ("G9", true)] {
        let with = "main display \(main)\(keep ? ", kept by the setting" : "")"
        scenario("places, \(with): restart of the app") { start([LAPTOP, G9], below, main: main, keepMain: keep); expectSetup("before", below, main: main); World.app!.relaunchApp(); after(60); expectSetup("after", below, main: main) }
        scenario("places, \(with): a wake where macOS moved everything") { start([LAPTOP, G9], below, main: main, keepMain: keep); World.macOSLayout(); World.notify("macOS moved the displays"); macWakes(); after(30); expectSetup("awake", below, main: main) }
        scenario("places, \(with): Quit, then the user starts the app and picks the preset") { start([LAPTOP, G9], below, main: main, keepMain: keep); World.app!.quitApp(); after(10); expectNoApp(); World.startApp(); after(30)
            expectIdle("started"); choose(preset); after(60); expectSetup("preset on", below, main: main) }
        for away in [1.0, 3, 6, 35] { for back in [false, true] { scenario("places, \(with): the G9 away \(away) s\(back ? ", macOS puts the mirror back" : "")") { start([LAPTOP, G9], below, main: main, keepMain: keep); World.unplug("G9"); after(away)
            World.plug(G9, mirrorBack: back); after(60); expectSetup("back", below, main: main); World.app!.relaunchApp(); after(60); expectSetup("after a restart", below, main: main) } } }
    }
    scenario("places: the user moves the display, then a restart") { start([LAPTOP, G9], below); World.arrange(["laptop": (0, -1117)], main: "laptop"); after(10); World.app!.relaunchApp(); after(60)
        expectSetup("after", ["laptop": (0, -1117)], main: "laptop") }
    for late in [1.0, 3] { scenario("places: the user moves the display \(late) s after a wake finished") { start([LAPTOP, G9], below); macWakes(); after(5 + late); World.arrange(["laptop": (0, -1117)], main: "laptop"); after(20)
        macWakes(); after(30); expectSetup("after one more wake", ["laptop": (0, -1117)], main: "laptop") } }
    scenario("places: the setting for the main display is switched off, and the user picks the laptop") { start([LAPTOP, G9], below, main: "G9", keepMain: true); UserDefaults.standard.set(false, forKey: "keepExternalAsMainDisplay")
        World.arrange([:], main: "laptop"); after(10); macWakes(); after(30); expectSetup("awake", below, main: "laptop") }
    scenario("places: the screens sleep, the displays leave one after the other") { start([LAPTOP, DELL, G9], ["laptop": (600, 1440), "Dell": (-2560, 300)], main: "laptop")
        World.unplug("Dell"); after(20); World.arrange(["laptop": (0, -1117)], main: "laptop"); after(20)            // the user has a layout for two displays, too
        World.plug(DELL); after(20); expectSetup("the Dell is back", ["laptop": (600, 1440), "Dell": (-2560, 300)], main: "laptop")
        screensSleep(); World.unplug("Dell"); after(3); World.unplug("G9"); after(600); screensWake(); after(1); World.plug(G9); after(4); World.plug(DELL); after(40)
        expectSetup("awake", ["laptop": (600, 1440), "Dell": (-2560, 300)], main: "laptop"); World.unplug("Dell"); after(20); expectSetup("without the Dell", ["laptop": (0, -1117)], main: "laptop") }

    scenario("places: the screens sleep, and a set of displays shows up that the app does not know") { start([LAPTOP, DELL, G9], ["laptop": (600, 1440), "Dell": (-2560, 300)], main: "laptop"); let known = knownSets()
        screensSleep(); World.unplug("Dell"); after(30); expect(knownSets() == known, "the app saved the layout of the sleep"); World.plug(DELL); after(3); screensWake(); after(40)
        expectSetup("awake", ["laptop": (600, 1440), "Dell": (-2560, 300)], main: "laptop") }
    scenario("places: the screens sleep while a restore waits, and nothing follows the wake") { start([LAPTOP, G9], below, main: "laptop"); World.unplug("G9"); after(3); World.plug(G9, mirrorBack: true); after(1.5); screensSleep(); after(600)
        quietly { screensWake(); after(10) }; expectSetup("awake", below, main: "laptop") }
    scenario("places: the setting for the main display counts, not the saved one") { start([LAPTOP, G9], below, main: "laptop"); UserDefaults.standard.set(true, forKey: "keepExternalAsMainDisplay"); World.app!.relaunchApp(); after(60)
        expectSetup("after a restart", below, main: "G9") }
    scenario("places: the user never moved a display, and macOS picks another place after a dropout") { start([LAPTOP, G9]); let first = World.place("laptop")!
        World.macOSLayout = { World.defaultLayout(); World.change("laptop") { $0.x = 0; $0.y = 1440 }; World.change("virtual") { $0.x = 0; $0.y = 0 }; World.change("G9") { $0.x = 0; $0.y = 0 } }
        World.unplug("G9"); after(60); World.plug(G9); after(60); expectSetup("back", ["laptop": first]) }
    scenario("places: many notifications give one restore") { start([LAPTOP, G9], below, main: "laptop"); World.unplug("G9"); after(3); World.placements = 0; quietly { World.plug(G9, mirrorBack: true) }
        for _ in 0..<5 { World.notify("one more"); after(0.8) }; after(20); expectSetup("back", below, main: "laptop"); expect(World.placements == 1, "\(World.placements) placements") }
    scenario("places: in the mirror, the monitor has a size of its own") { var g9 = G9; g9.sizeInMirror = (3840, 1080); start([LAPTOP, g9], below, main: "laptop"); World.app!.relaunchApp(); after(60); expectSetup("after a restart", below, main: "laptop")
        World.arrange(["laptop": (0, -1117)], main: "laptop"); after(20); macWakes(); after(30); expectSetup("moved by the user, then a wake", ["laptop": (0, -1117)], main: "laptop") }

    for late in [5.0, 12, 20, 30] { scenario("places: the Mac wakes, the G9 comes \(late) s later, and macOS puts the mirror back") { start([LAPTOP, G9], below, main: "laptop"); screensSleep(); after(5); quietly { World.unplug("G9") }
        after(600); macWakes(); World.notify("the displays after the wake"); after(late); World.plug(G9, mirrorBack: true); after(60); expectSetup("back", below, main: "laptop") } }
    scenario("places: a preset by hand 2 s after a wake in which macOS moved the displays") { start([LAPTOP, G9], below, main: "laptop"); screensSleep(); after(600); quietly { World.macOSLayout() }; macWakes(); after(2)
        choose(otherPreset); after(60); choose(preset); after(60); expectSetup("later", below, main: "laptop") }
    for away in [1.0, 1.5, 2, 3] { scenario("places: the Dell goes away for \(away) s") { let places: Places = ["laptop": (600, 1440), "Dell": (-2560, 300)]
        start([LAPTOP, DELL, G9], places, main: "laptop"); World.unplug("Dell"); after(away); World.plug(DELL); after(60); expectSetup("back", places, main: "laptop") } }

    // Another app changes a mode.
    for told in [true, false] { scenario("slide show: 10 minutes at 1920x1080\(told ? "" : ", no notification at the end")") { start([LAPTOP, G9], below, main: "laptop")
        World.change("G9") { $0.mirrors = 0; $0.sizeOfOtherApp = (1920, 1080) }; World.macOSLayout(); World.notify("the show starts"); after(600); expect(World.placements == 0 || World.placementsDuringOtherApp == 0, "placed")
        World.change("G9") { $0.sizeOfOtherApp = nil }; if told { World.notify("the show ends") }; after(60); expectSetup("after the show", below, main: "laptop") } }
    scenario("slide show: it starts 1 s after a display change") { start([LAPTOP, G9], below, main: "laptop"); World.notify("a change without an effect"); after(1); World.change("G9") { $0.mirrors = 0; $0.sizeOfOtherApp = (1920, 1080) }
        World.macOSLayout(); World.notify("the show starts"); after(600); World.change("G9") { $0.sizeOfOtherApp = nil }; World.notify("the show ends"); after(60); expectSetup("after the show", below, main: "laptop") }
    for size in [(1920, 1080), (3840, 1080)] { for seconds in [30.0, 70, 600, 3600] { scenario("a game holds the monitor at \(size.0)x\(size.1) for \(seconds) s, and macOS refuses the mirror in that time") { start([LAPTOP, G9], below, main: "laptop"); let id = World.app!.currentVirtualID
        World.mirrorFails = ["G9"]; World.change("G9") { $0.mirrors = 0; $0.sizeOfOtherApp = size }; World.macOSLayout(); World.notify("the game starts"); after(seconds); World.mirrorFails = []
        World.change("G9") { $0.sizeOfOtherApp = nil }; World.notify("the game ends"); after(60); expectSetup("after the game", below, main: "laptop"); expect(World.app!.currentVirtualID == id, "a new virtual display") } } }
    scenario("slide show: a wake while it runs") { start([LAPTOP, G9], below, main: "laptop"); World.change("G9") { $0.mirrors = 0; $0.sizeOfOtherApp = (1920, 1080) }; World.macOSLayout(); World.notify("the show starts"); after(60)
        macWakes(); after(60); World.change("G9") { $0.sizeOfOtherApp = nil }; World.notify("the show ends"); after(60); expectSetup("after the show", below, main: "laptop") }
    scenario("small mode: another app sets the virtual display to 800x600") { start([LAPTOP, G9], below, main: "laptop"); World.change("virtual") { $0.width = 800; $0.height = 600 }; World.macOSLayout(); World.notify("800x600"); after(60)
        expectSetup("corrected", below, main: "laptop"); macWakes(); after(30); expectSetup("after a wake", below, main: "laptop") }
    scenario("small mode: it stays for a minute") { start([LAPTOP, G9], below, main: "laptop"); World.modeCorrectionWorks = false; World.change("virtual") { $0.width = 800; $0.height = 600 }; World.macOSLayout(); World.notify("800x600"); after(60)
        World.modeCorrectionWorks = true; World.app!.ensureVirtualDisplayMode(); after(30); expectSetup("corrected", below, main: "laptop") }
    scenario("small mode: the virtual display never gets the size of the preset, the user moves the display") { start([LAPTOP, G9], below, main: "laptop"); World.modeCorrectionWorks = false; World.change("virtual") { $0.width = 5000 }; World.notify("5000 points"); after(20)
        World.arrange(["laptop": (100, 1440)], main: "laptop"); after(60); expectSetup("later", ["laptop": (100, 1440)], main: "laptop") }

    // Two and three displays next to the G9.
    let row: Places = ["laptop": (5120, 0), "Dell": (6848, 0)], desk: Places = ["laptop": (600, 1440), "Dell": (5120, 0)], three: Places = ["laptop": (600, 1440), "Dell": (-2560, 300), "LG": (5120, 200)]
    for (name, places) in [("in a row", row), ("around the G9", desk)] { for main in ["laptop", "G9", "Dell"] {
        scenario("lid, displays \(name), main display \(main): closed, a sleep, open at the wake") { start([LAPTOP, DELL, G9], places, main: main); expectSetup("before", places, main: main); World.unplug("laptop"); after(20)
            screensSleep(); after(600); quietly { World.plug(LAPTOP) }; macWakes(); World.notify("the wake"); after(30); expectSetup("open", places, main: main) }
        scenario("lid, displays \(name), main display \(main): closed and open while awake") { start([LAPTOP, DELL, G9], places, main: main); World.unplug("laptop"); after(20); expectSetup("closed"); World.plug(LAPTOP); after(20)
            expectSetup("open", places, main: main); macWakes(); after(30); expectSetup("after a wake", places, main: main) }
        scenario("lid, displays \(name), main display \(main): open 10 s after a start") { start([LAPTOP, DELL, G9], places, main: main); World.unplug("laptop"); after(20); World.app!.relaunchApp(); after(28); World.plug(LAPTOP); after(20)
            expectSetup("open", places, main: main) }
    } }
    scenario("three displays: each one away and back") { start([LAPTOP, DELL, LG, G9], three, main: "laptop"); expectSetup("before", three, main: "laptop")
        for d in [DELL, LG, LAPTOP] { World.unplug(d.name); after(20); World.plug(d); after(20); expectSetup("\(d.name) is back", three, main: "laptop") } }
    scenario("three displays: a dock, all leave and come one after the other") { start([LAPTOP, DELL, LG, G9], three, main: "laptop"); for _ in 0..<2 { World.unplug("LG"); after(1); World.unplug("Dell"); after(1); World.unplug("G9"); after(60)
        World.plug(DELL); after(2); World.plug(G9); after(3); World.plug(LG); after(60); expectSetup("back", three, main: "laptop") } }
    scenario("three displays: a restart, the LG comes 25 s after the start") { start([LAPTOP, DELL, LG, G9], three, main: "laptop"); World.app!.relaunchApp(); after(1); World.unplug("LG"); after(30); World.plug(LG); after(20); expectSetup("complete", three, main: "laptop") }
    scenario("a new display gets the place from macOS, and it stays") { start([DELL, G9], left); World.plug(LG); after(20); let macOS: Places = ["Dell": World.place("Dell")!, "LG": World.place("LG")!]
        macWakes(); after(30); expectSetup("after a wake", macOS); World.unplug("LG"); after(20); expectSetup("without the new display", left) }
    for serial in [UInt32(0), 0x01010101] { scenario("two displays of one model with the serial number \(serial)") { var a = DELL, b = moved(DELL, id: 4, serial: serial); a.serial = serial; a.name = "Dell A"; b.name = "Dell B"
        World.macOSLayout = { World.change("virtual") { $0.x = 0; $0.y = 0 }; World.change("G9") { $0.x = 0; $0.y = 0 }; World.change("Dell A") { $0.x = -2560; $0.y = 0 }; World.change("Dell B") { $0.x = 5120; $0.y = 0 } }
        start([a, b, G9]); World.placements = 0; macWakes(); after(30); World.app!.relaunchApp(); after(60); expectSetup("later", ["Dell A": (-2560, 0), "Dell B": (5120, 0)]); expect(World.placements == 0, "the app placed displays")
        expect(knownSets().isEmpty, "saved: \(knownSets())") } }
    scenario("a display with a larger resolution than at the save") { start([DELL, G9], left); var large = DELL; large.width = 3008; large.height = 1692; World.unplug("Dell"); after(20); World.plug(large); after(20); expectSetup("larger", mirror: ["G9"])
        let macOS = World.place("Dell")!; macWakes(); after(30); expectSetup("after a wake", ["Dell": macOS]) }
    scenario("the monitor in its own mode has the size of the preset") { var g9 = G9; g9.width = 5120; g9.height = 1440; start([LAPTOP, g9], below, main: "laptop"); World.app!.quitApp(); after(10); World.startApp(); after(30)
        choose(preset); after(60); expectSetup("preset on", below, main: "laptop") }
}
func knownSets() -> [String] { (UserDefaults.standard.dictionary(forKey: "savedDisplayArrangements") ?? [:]).keys.sorted() }
func expectNoApp() { expect(World.app == nil && World.mirrored.isEmpty, "the app is still there, or the mirror is") }

@main struct Main { static func main() {
    let arguments = CommandLine.arguments.dropFirst()
    showLog = arguments.contains("-v")
    only = arguments.first { !$0.hasPrefix("-") }
    var patterns: [(String, [Double], Bool)] = [("one notification", [0.1], true), ("two notifications", [0.1, 1.1], true), ("late notifications", [0.8, 2.5], true), ("notifications as measured", [0.1, 1.1], true)]
    if arguments.contains("--as-measured") { patterns.removeFirst(3) }
    if arguments.contains("--keep-released") { patterns = [("virtual displays that end with the app only", [0.1], false)] }
    for (name, delays, atOnce) in patterns {
        if showLog && name == "two notifications" { break }
        let before = failures
        macOSBehaviour = { World.notifications = delays; World.virtualDisplaysEndAtOnce = atOnce; World.asMeasured = name.hasSuffix("as measured") }
        monitorCases()
        choiceCases()
        failedSetupCases()
        autoApplyOffCases()
        endedMirrorCases()
        arrangementCases()
        print("\(failures - before) failures with \(name)")
    }
    print("\(failures) failures in \(checks) display checks")
    exit(failures == 0 ? 0 : 1)
} }
