#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

{
cat <<'SWIFT'
import Foundation
import CoreGraphics

struct NSMenuItem { let representedObject: Any }
func debugLog(_ message: String) {}
struct StatusWindowController {
    static let shared = Self()
    func show(message: String) {}
    static var status = ""
    func updateStatus(_ message: String) { Self.status = message }
    func hide() {}
    func hide(after seconds: Double) { DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { self.hide() } }
}
struct UserDefaults {
    static let standard = Self()
    func dictionary(forKey: String) -> [String: Any]? { nil }
    static var autoApply = true
    func bool(forKey: String) -> Bool { Self.autoApply }
    func string(forKey: String) -> String? { "g9-57-4800x1350" }
    func integer(forKey: String) -> Int { 0 }
    func object(forKey: String) -> Any? { nil }
    func set(_ value: Any, forKey: String) {}
}
struct DispatchQueue {
    static let main = Self()
    static var pending: [() -> Void] = []
    func asyncAfter(deadline: DispatchTime, execute: @escaping () -> Void) {
        Self.pending.append(execute)
    }
    static func advance() { if !pending.isEmpty { pending.removeFirst()() } }
}
final class VirtualDisplayManager {
    static let instance = VirtualDisplayManager()
    static func shared() -> VirtualDisplayManager { instance }
    var created: Double?, pinned: Double?, refuses = false
    var destroyed: UInt32?
    var notchMenuBarEnabled = false
    var notchFailure: String?
    func resetAllMirroring() {}
    func destroyAllVirtualDisplays() {}
    func createVirtualDisplay(withWidth: UInt32, height: UInt32, ppi: UInt32, hiDPI: Bool,
                              name: String, refreshRate: Double, matchingDisplay: UInt32) -> UInt32 {
        created = refreshRate
        return 42
    }
    func mirrorDisplay(_ source: UInt32, toDisplay: UInt32, atRate: Double) -> Bool {
        if refuses { return false }
        pinned = atRate
        return true
    }
    func destroyVirtualDisplay(_ id: UInt32) { destroyed = id }
}
func VDMNativePixelSize(_ id: UInt32, _ width: inout Int, _ height: inout Int) -> Bool { false }
// The display that the panel mirrors now. Hides the CoreGraphics function.
var mirrorSource: UInt32 = 0
func CGDisplayMirrorsDisplay(_ id: UInt32) -> UInt32 { mirrorSource }
var vendorNumber: UInt32 = 0x4C2D
func CGDisplayVendorNumber(_ id: UInt32) -> UInt32 { vendorNumber }
final class Setup {
    var setupGeneration = 0, currentVirtualID: UInt32 = 0, targetExternalDisplayID: UInt32 = 0, displayOfSetup: UInt32 = 0
    var isActive = false, isRestarting = false, isSettingUp = false, wasDisconnected = false
    var disconnectConfirmationPending = false, orphanStays = false, presetWaits = false, failedSetups = 0, setupDropouts = 0, needsNewConnection = false, monitorMissingSince: Date?
    var currentPresetName = ""
    let kWasDisconnectedKey = "disconnected", maxMirrorRetries = 3, maxSetupDropouts = 6
    let kBoundMonitorVendorKey = "vendor", kBoundMonitorPixelsKey = "pixels"
    let kAutoApplyOnConnectKey = "auto", kLastPresetKey = "preset"
    func scheduleDisconnectConfirmation() {}
    func repinIfDeepMirrorFormed() {}
    // The mirror check. As in the real one, a stream that ended asleep gets no mirror
    // while the screens sleep, and its wait ends only when the mirror is there.
    var mirrorIntact = false, mirrorChecks = 0
    @discardableResult func ensureMirrorIntact(afterDisplayChange: Bool = false) -> Bool {
        if streamFallbackPending && screensAsleep { return false }
        mirrorChecks += 1
        if streamFallbackPending && mirrorIntact { streamFallbackPending = false }
        return mirrorIntact
    }
    var online = true, rate = 120.0
    var size: CGSize? = CGSize(width: 7680, height: 2160)
    func nativePixelSize(_ id: UInt32) -> CGSize? { size }
    @discardableResult func logPanelModeSummary(_ id: UInt32) -> CGSize? { size }
    func getDisplayRefreshRate(_ id: UInt32) -> Double { rate }
    func displayIsOnline(_ id: UInt32) -> Bool { online }
    var external: UInt32? = 1
    func findExternalDisplay() -> UInt32? { external }
    func findRealPhysicalMonitor(verbose: Bool) -> UInt32? { 1 }
    func connectedMonitorMatchesSavedPreset() -> Bool { true }
    func hasOrphanedVirtualDisplay() -> Bool { false }
    var relaunchAllowed = false, relaunches = 0
    func relaunchApp(planned: Bool = true) { precondition(relaunchAllowed); relaunches += 1 }
    @discardableResult func stopWaitingForMonitor() -> Bool { defer { wasDisconnected = false }; return wasDisconnected }
    func saveCurrentPreset(_ name: String) {}
    func migratePresetName(_ name: String) -> String { name }
    typealias MonitorIdentity = (vendor: Int, model: Int, serial: Int)
    var savedBeforeChoice: (generation: Int, monitor: MonitorIdentity?)?
    func monitorIdentity(_ id: UInt32) -> MonitorIdentity { (1, 2, 3) }
    func savedMonitor() -> MonitorIdentity? { (1, 2, 3) }
    func isComplete(_ monitor: MonitorIdentity) -> Bool { true }
    func canBeTheSame(_ first: MonitorIdentity, _ now: MonitorIdentity) -> Bool { true }
    func together(_ first: MonitorIdentity, _ now: MonitorIdentity) -> MonitorIdentity { now }
    func saveMonitorFingerprint(_ monitor: MonitorIdentity, size: CGSize? = nil) {}
    func saveMonitor(_ displayID: CGDirectDisplayID) {}
    func completeSavedMonitor() {}
    func noteOtherMonitors() {}
    func noteOtherMonitors(than monitor: MonitorIdentity, size: CGSize?, nextTo displayID: UInt32) {}
    func displayMatchesSavedFingerprint(_ id: UInt32) -> Bool { true }
    func isAnotherMonitor(_ id: UInt32) -> Bool { false }
    func identityIsReadable(_ id: UInt32) -> Bool { true }
    func takeTheG9(for config: PresetConfig, savedBefore: MonitorIdentity?) {}
    func monitorContext() -> MonitorContext { MonitorContext() }
    var repinned: Double?
    func scheduleAdaptiveSyncRepin(target: UInt32, rate: Double) { repinned = rate }
    func reassertPreferencesAfterSetup() {}
    func verifyBackingScale(externalID: UInt32, config: PresetConfig) {}
    func rebuildMenu() {}
    func suppressArrangementSaving(for seconds: Double = 4.0) {}
    func saveCurrentDisplayArrangement(force: Bool = false) {}
    func scheduleSaveDisplayArrangement() {}
    var arrangementRestorePending = false, monitorWasAway = false, mirroredPanelHasVirtualSize = false
    var saveArrangementTimer: Timer?
    func scheduleArrangementRestore() {
        arrangementRestorePending = true
        DispatchQueue.main.asyncAfter(deadline: .now()) { self.arrangementRestorePending = false }
    }
    func virtualDisplayHasPresetSize() -> Bool { true }
    func displaysChangedToKnownSet() -> Bool { false }
    var othersAtLastLook: Set<UInt32> = []
    func displaysNextTo(_ id: UInt32) -> [(id: UInt32, key: String)] { [] }
    // Panel modes, the virtual display mode check and the stream option.
    var virtualDisplayConfig: PresetConfig?
    var virtualModeFixTimes: [Date] = []
    var boundPanelNativeWidth = 0, boundPanelNativeHeight = 0
    func presetUsesPanelOwnMode(_ config: PresetConfig, panel: UInt32) -> Bool { false }
    func applyPanelOwnMode(config: PresetConfig, externalID: UInt32) {}
    @discardableResult func ensureVirtualDisplayMode() -> Bool { true }
    struct MonitorMenu { func logSnapshot(_ log: (String) -> Void) {} }
    let monitorMenu = MonitorMenu()
    var stream = false, streamStarts = false, streamActive = false
    var screensAsleep = false, streamFallbackPending = false, streamFallbackLookScheduled = false
    var streamSavedPanelMode: Int?
    func streamWanted() -> Bool { stream }
    func beginStream(virtualID: UInt32, externalID: UInt32, rate: Double, generation: Int,
                     completion: @escaping (Bool) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now()) {
            self.streamActive = self.streamStarts
            completion(self.streamStarts)
        }
    }
    func stopStream(restorePanel: Bool) { streamActive = false }
    // The notch menu bar option. See notch-menu-bar.sh.
    func notchMenuBarWanted() -> Bool { false }
    // A game in full screen that captured the monitor. See displays.sh.
    var monitorIsCaptured = false
    func anotherAppHoldsADisplay() -> Bool { monitorIsCaptured }
    func restoreLater() { waitForMonitor() }
    func forgetFailedSetups() { failedSetups = 0; setupDropouts = 0; needsNewConnection = false }
    func lookForNewConnection(atDisplayChange: Bool = false) {}
    func endMirrorOnOtherDisplays() {}
SWIFT
sed -En '/^    (@objc )?func (handleDisplayConfigurationChange|applyPreset|applyPickedPreset|assessDisplayStateAfterWake|waitForMonitor|restorePreset|removeDisplayOfReplacedSetup|createVirtualDisplayAsync|performMirror|finishSetup|panelStillMatches|handleStreamStopped|finishStreamFallback|scheduleStreamFallbackLook)\(/,/^    }/ { s/@objc //; p; }' Sources/HiDPIDisplayApp.swift
echo '}'
sed -n '/^struct PresetConfig {/,/^}/p; /^let presetConfigs:/,/^]/p' Sources/HiDPIDisplayApp.swift
sed -n '/^struct MonitorContext {/,/^}/p' Sources/MonitorTools.swift
cat <<'SWIFT'
var failures = 0, checks = 0
for wake in [true, false] {
    for change in ["stable", "offline", "rate", "grid", "manual", "fractional", "unknown", "lost size", "superseded",
                   "deep mirror", "stream", "stream fallback", "stream fallback rate", "third failure", "no identity", "no vendor"] {
        checks += 1
        DispatchQueue.pending = []
        mirrorSource = 0
        vendorNumber = 0x4C2D
        let manager = VirtualDisplayManager.shared()
        manager.pinned = nil
        manager.destroyed = nil
        UserDefaults.autoApply = change != "manual"
        let retries = UserDefaults.autoApply && change != "third failure"
        let app = Setup()
        if change == "unknown" { app.size = nil }
        app.stream = change.hasPrefix("stream")
        app.streamStarts = change == "stream"
        let preset = "g9-57-4800x1350"
        if wake {
            app.assessDisplayStateAfterWake(preset: preset, attempt: 1, generation: 0)
        } else {
            app.failedSetups = 2   // the choice starts the count again
            app.applyPreset(NSMenuItem(representedObject: preset))
        }
        // Two setups after the choice or after the wake failed.
        if change == "third failure" { app.failedSetups = 2 }
        DispatchQueue.advance()
        precondition(app.currentVirtualID == 42 && manager.created == 120)
        switch change {
        case "fractional": app.rate = 119.88
        case "lost size": app.size = nil
        case "offline": app.online = false
        case "rate", "manual", "third failure": app.rate = 60
        case "grid": app.size = CGSize(width: 5120, height: 1440)
        // The monitor is gone, and a display without an identity is there: macOS gives 'unkn' or 0.
        case "no identity", "no vendor": app.size = CGSize(width: 1920, height: 1080); vendorNumber = change == "no vendor" ? 0 : 0x756E6B6E
        case "superseded": app.setupGeneration += 1
        // The panel left the online list because it mirrors the new display already.
        // Its modes are unreadable in that state, so the size and the rate are too.
        case "deep mirror": app.online = false; mirrorSource = 42; app.size = nil; app.rate = 60
        default: break
        }
        DispatchQueue.advance()
        if app.stream {
            // The stream start is pending. The panel can change before it ends.
            if change == "stream fallback rate" { app.rate = 60 }
            DispatchQueue.advance()
        }
        var ok: Bool
        switch change {
        case "stable", "fractional", "unknown", "deep mirror", "stream fallback":
            ok = manager.pinned == 120 && app.repinned == 120 && app.isActive && manager.destroyed == nil
        case "stream": ok = manager.pinned == nil && app.isActive && app.streamActive && manager.destroyed == nil
        case "superseded": ok = manager.pinned == nil && manager.destroyed == nil
        default:
            // A monitor that went away has a count of its own.
            let wentAway = ["offline", "no identity", "no vendor"].contains(change)
            ok = manager.pinned == nil && manager.destroyed == 42 && app.wasDisconnected == retries && !app.isSettingUp
                && app.setupDropouts == (wentAway ? 1 : 0) && app.failedSetups == (wentAway ? 0 : change == "third failure" ? 3 : 1)
        }
        if ok && manager.destroyed != nil {
            app.online = true
            vendorNumber = 0x4C2D
            app.size = CGSize(width: 7680, height: 2160)
            app.handleDisplayConfigurationChange()
            for _ in 0..<6 where !DispatchQueue.pending.isEmpty { DispatchQueue.advance() }
            if retries {
                ok = app.isActive && manager.created == app.rate && manager.pinned == app.rate
            } else {
                ok = manager.pinned == nil && StatusWindowController.status.contains("manually")
            }
        }
        if !ok {
            failures += 1
            print("FAIL \(wake ? "wake" : "menu") \(change): pin=\(String(describing: manager.pinned)) retry=\(app.wasDisconnected)")
        }
    }
}
// A stream that ends while the screens are asleep. A display that is asleep takes no
// mirror, so the app waits for the wake. Cases: the mirror starts after the wake, it does
// not start, the monitor shows up late, and a stream that ends with the screens awake.
for change in ["asleep", "asleep, no mirror after the wake", "asleep, monitor late", "awake",
               "asleep, display change first after the wake", "asleep, display change first, no mirror",
               "asleep, wake assessment while asleep again"] {
    checks += 1
    DispatchQueue.pending = []
    let manager = VirtualDisplayManager.shared()
    manager.pinned = nil
    manager.destroyed = nil
    let app = Setup()
    app.isActive = true
    app.currentVirtualID = 42
    app.streamActive = true
    app.screensAsleep = change != "awake"
    app.handleStreamStopped("test")
    var ok: Bool
    if change == "awake" {
        // The mirror goes back at once, as before.
        ok = manager.pinned == 120 && !app.streamFallbackPending && app.mirrorChecks == 0
    } else {
        ok = manager.pinned == nil && app.streamFallbackPending && !app.streamActive
        // A display change and a wake timer that fire during the sleep do nothing.
        app.handleDisplayConfigurationChange()
        app.finishStreamFallback(attempt: 1)
        ok = ok && app.mirrorChecks == 0 && manager.pinned == nil && DispatchQueue.pending.isEmpty
        if change == "asleep, wake assessment while asleep again" {
            // A system wake, and the screens sleep again before the assessment looks.
            app.isSettingUp = true
            app.assessDisplayStateAfterWake(preset: "g9-57-4800x1350", attempt: 1, generation: app.setupGeneration)
            ok = ok && app.mirrorChecks == 0 && !app.isSettingUp && app.streamFallbackPending && manager.destroyed == nil
        }
        app.screensAsleep = false
        app.mirrorIntact = !change.hasSuffix("no mirror after the wake") && !change.hasSuffix("no mirror")
        app.relaunchAllowed = !app.mirrorIntact
        if change.contains("display change first") {
            // The display change comes before the timer from the screen wake.
            mirrorSource = 0
            app.handleDisplayConfigurationChange()
            if app.mirrorIntact {
                // The mirror is back: no look waits. The one timer is the arrangement restore
                // that follows a mirror that the handler put back.
                ok = ok && app.relaunches == 0 && !app.streamFallbackPending && app.mirrorChecks == 1
                    && DispatchQueue.pending.count == 1 && app.arrangementRestorePending
            } else {
                // No restart at once. One look waits, and a second display change adds none.
                ok = ok && app.relaunches == 0 && app.streamFallbackPending && app.mirrorChecks == 1
                    && DispatchQueue.pending.count == 1
                app.handleDisplayConfigurationChange()
                ok = ok && app.relaunches == 0 && app.mirrorChecks == 2 && DispatchQueue.pending.count == 1
                DispatchQueue.advance()   // the look: the mirror still does not start, so the app restarts
                ok = ok && app.mirrorChecks == 3 && app.relaunches == 1 && !app.streamFallbackPending
            }
            app.mirrorChecks = 1
            app.finishStreamFallback(attempt: 1)   // a later timer finds nothing to do
        } else if change == "asleep, monitor late" {
            app.external = nil
            app.finishStreamFallback(attempt: 1)
            ok = ok && app.mirrorChecks == 0 && DispatchQueue.pending.count == 1
            app.external = 1
            DispatchQueue.advance()
        } else {
            app.finishStreamFallback(attempt: 1)
        }
        ok = ok && app.mirrorChecks == 1 && app.relaunches == (app.mirrorIntact ? 0 : 1) && !app.streamFallbackPending
    }
    if !ok {
        failures += 1
        print("FAIL stream ended \(change): checks=\(app.mirrorChecks) pin=\(String(describing: manager.pinned)) restarts=\(app.relaunches)")
    }
}
// A game holds a display when the stream ends, or when the mirror must come back after a
// sleep. macOS refuses the mirror then. The app must not restart itself for that: a restart
// ends the virtual display. The look after the game puts the mirror back.
for change in ["awake", "asleep"] {
    checks += 1
    DispatchQueue.pending = []
    let manager = VirtualDisplayManager.shared()
    manager.pinned = nil
    manager.destroyed = nil
    manager.refuses = true
    let app = Setup()
    app.isActive = true
    app.currentVirtualID = 42
    app.streamActive = true
    app.relaunchAllowed = true   // a restart here is an error, and the checks below count it
    app.monitorIsCaptured = true
    app.screensAsleep = change == "asleep"
    app.handleStreamStopped("test")
    app.screensAsleep = false
    for _ in 0..<3 where app.streamFallbackPending { app.finishStreamFallback(attempt: 1) }
    var ok = app.relaunches == 0 && app.streamFallbackPending && app.mirrorChecks == 3 && manager.destroyed == nil
    app.monitorIsCaptured = false
    app.mirrorIntact = true
    manager.refuses = false
    app.finishStreamFallback(attempt: 1)
    ok = ok && app.relaunches == 0 && !app.streamFallbackPending && app.mirrorChecks == 4
    if !ok {
        failures += 1
        print("FAIL stream ended \(change), a game holds a display: checks=\(app.mirrorChecks) restarts=\(app.relaunches) waits=\(app.streamFallbackPending)")
    }
}
// The timer from the screen wake: with nothing to do it does nothing, it waits for a
// setup that runs, and it gives up without a restart when no monitor shows up.
for change in ["nothing waits", "a setup runs", "no monitor shows up", "the virtual display is late", "the virtual display is gone"] {
    checks += 1
    DispatchQueue.pending = []
    let app = Setup()
    app.isActive = true
    app.currentVirtualID = 42
    app.mirrorIntact = false
    app.relaunchAllowed = true   // a restart here is an error, and the checks below count it
    var ok: Bool
    switch change {
    case "nothing waits":
        app.finishStreamFallback(attempt: 1)
        ok = app.mirrorChecks == 0 && app.relaunches == 0 && DispatchQueue.pending.isEmpty
    case "a setup runs":
        app.streamFallbackPending = true
        app.mirrorIntact = true
        app.isSettingUp = true
        app.finishStreamFallback(attempt: 1)
        ok = app.mirrorChecks == 0 && DispatchQueue.pending.count == 1 && app.streamFallbackPending
        app.isSettingUp = false
        DispatchQueue.advance()
        ok = ok && app.mirrorChecks == 1 && !app.streamFallbackPending && app.relaunches == 0
    case "the virtual display is late":
        app.streamFallbackPending = true
        app.mirrorIntact = true
        app.online = false
        app.finishStreamFallback(attempt: 1)
        ok = app.mirrorChecks == 0 && app.relaunches == 0 && DispatchQueue.pending.count == 1
        app.online = true
        DispatchQueue.advance()
        ok = ok && app.mirrorChecks == 1 && app.relaunches == 0 && !app.streamFallbackPending
    case "the virtual display is gone":
        // After the last look the app tries, and a failure restarts it.
        app.streamFallbackPending = true
        app.online = false
        app.finishStreamFallback(attempt: 1)
        var rounds = 0
        while !DispatchQueue.pending.isEmpty && rounds < 20 { DispatchQueue.advance(); rounds += 1 }
        ok = rounds == 7 && app.mirrorChecks == 1 && app.relaunches == 1 && !app.streamFallbackPending
    default:
        app.streamFallbackPending = true
        app.external = nil
        app.finishStreamFallback(attempt: 1)
        var rounds = 0
        while !DispatchQueue.pending.isEmpty && rounds < 20 { DispatchQueue.advance(); rounds += 1 }
        ok = rounds == 7 && app.mirrorChecks == 0 && app.relaunches == 0 && app.streamFallbackPending
    }
    if !ok {
        failures += 1
        print("FAIL wake timer, \(change): checks=\(app.mirrorChecks) restarts=\(app.relaunches) waits=\(app.streamFallbackPending)")
    }
}
// The Mac wakes and macOS refuses the mirror. When a game holds the monitor, a new virtual
// display cannot help, so the app keeps the one it has. Without a game it makes a new one.
for captured in [true, false] {
    checks += 1
    DispatchQueue.pending = []
    let manager = VirtualDisplayManager.shared()
    manager.created = nil
    manager.destroyed = nil
    let app = Setup()
    app.isActive = true
    app.isSettingUp = true
    app.currentVirtualID = 42
    app.monitorIsCaptured = captured
    app.assessDisplayStateAfterWake(preset: "g9-57-4800x1350", attempt: 1, generation: 0)
    var rounds = 0
    while !DispatchQueue.pending.isEmpty && rounds < 20 { DispatchQueue.advance(); rounds += 1 }
    let kept = manager.created == nil && manager.destroyed == nil && app.isActive && app.currentVirtualID == 42
        && !app.isSettingUp && app.monitorWasAway && rounds == 0
    if app.mirrorChecks != 1 || kept != captured || (!captured && manager.created == nil) {
        failures += 1
        print("FAIL wake, the monitor \(captured ? "is" : "is not") captured: checks=\(app.mirrorChecks) created=\(String(describing: manager.created)) destroyed=\(String(describing: manager.destroyed)) rounds=\(rounds)")
    }
}
print("\(failures) failures in \(checks) mirror transition checks")
exit(failures == 0 ? 0 : 1)
SWIFT
} | swift -
