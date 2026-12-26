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
    expect(World.app?.waitsForOtherApp() == false, "\(when): the menu says that the preset waits")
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
func macWakes() { note("macOS", "the Mac wakes"); World.app?.handleWakeFromSleep(); wakeScreens() }
func moved(_ d: Display, id: UInt32? = nil, vendor: UInt32? = nil, model: UInt32? = nil, serial: UInt32? = nil) -> Display {
    Display(id: id ?? d.id, name: d.name, vendor: vendor ?? d.vendor, model: model ?? d.model, serial: serial ?? d.serial, width: d.width, height: d.height,
            native: d.native, rate: d.rate, widthInMM: d.widthInMM, builtIn: d.builtIn, deepMirror: d.deepMirror)
}
let below: Places = ["laptop": (600, 1440)], left: Places = ["laptop": (600, 1440), "Dell": (-2560, 300)]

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
        World.change("G9") { $0.vendor = G9.vendor; $0.model = G9.model; $0.serial = G9.serial }; World.notify("macOS has the identity of the G9"); after(60); expectSetup("back", below) }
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
    func endTheApp() { World.app!.applicationWillTerminate(Notification(name: Notification.Name("end"))); World.endApp(); after(5) }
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
    var patterns: [(String, [Double], Bool)] = [("one notification", [0.1], true), ("two notifications", [0.1, 1.1], true), ("late notifications", [0.8, 2.5], true)]
    if arguments.contains("--keep-released") { patterns = [("virtual displays that end with the app only", [0.1], false)] }
    for (name, delays, atOnce) in patterns {
        if showLog && name == "two notifications" { break }
        let before = failures
        macOSBehaviour = { World.notifications = delays; World.virtualDisplaysEndAtOnce = atOnce }
        monitorCases()
        arrangementCases()
        print("\(failures - before) failures with \(name)")
    }
    print("\(failures) failures in \(checks) display checks")
    exit(failures == 0 ? 0 : 1)
} }
