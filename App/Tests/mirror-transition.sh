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
}
struct UserDefaults {
    static let standard = Self()
    func dictionary(forKey: String) -> [String: Any]? { nil }
    static var autoApply = true
    func bool(forKey: String) -> Bool { Self.autoApply }
    func string(forKey: String) -> String? { "g9-57-4800x1350" }
    func integer(forKey: String) -> Int { 0 }
    func set(_ value: Any, forKey: String) {}
}
struct DispatchQueue {
    static let main = Self()
    static var pending: [() -> Void] = []
    func asyncAfter(deadline: DispatchTime, execute: @escaping () -> Void) {
        Self.pending.append(execute)
    }
    static func advance() { pending.removeFirst()() }
}
final class VirtualDisplayManager {
    static let instance = VirtualDisplayManager()
    static func shared() -> VirtualDisplayManager { instance }
    var created: Double?, pinned: Double?
    var destroyed: UInt32?
    func resetAllMirroring() {}
    func destroyAllVirtualDisplays() {}
    func createVirtualDisplay(withWidth: UInt32, height: UInt32, ppi: UInt32, hiDPI: Bool,
                              name: String, refreshRate: Double, matchingDisplay: UInt32) -> UInt32 {
        created = refreshRate
        return 42
    }
    func mirrorDisplay(_ source: UInt32, toDisplay: UInt32, atRate: Double) -> Bool {
        pinned = atRate
        return true
    }
    func destroyVirtualDisplay(_ id: UInt32) { destroyed = id }
}
final class Setup {
    var setupGeneration = 0, currentVirtualID: UInt32 = 0, targetExternalDisplayID: UInt32 = 0
    var isActive = false, isRestarting = false, isSettingUp = false, wasDisconnected = false
    var currentPresetName = ""
    let kMirrorFailureCountKey = "failures", kWasDisconnectedKey = "disconnected", maxMirrorRetries = 3
    let kAutoApplyOnConnectKey = "auto", kLastPresetKey = "preset"
    func scheduleDisconnectConfirmation() {}
    func repinIfDeepMirrorFormed() {}
    @discardableResult func ensureMirrorIntact() -> Bool { false }
    var online = true, rate = 120.0
    var size: CGSize? = CGSize(width: 7680, height: 2160)
    func nativePixelSize(_ id: UInt32) -> CGSize? { size }
    @discardableResult func logPanelModeSummary(_ id: UInt32) -> CGSize? { size }
    func getDisplayRefreshRate(_ id: UInt32) -> Double { rate }
    func displayIsOnline(_ id: UInt32) -> Bool { online }
    func findExternalDisplay() -> UInt32? { 1 }
    func findRealPhysicalMonitor(verbose: Bool) -> UInt32? { 1 }
    func connectedMonitorMatchesSavedPreset() -> Bool { true }
    func hasOrphanedVirtualDisplay() -> Bool { false }
    func relaunchApp() { fatalError() }
    func saveCurrentPreset(_ name: String) {}
    func migratePresetName(_ name: String) -> String { name }
    func saveMonitorFingerprint(_ id: UInt32) {}
    func scheduleAdaptiveSyncRepin(target: UInt32, rate: Double) {}
    func reassertPreferencesAfterSetup() {}
    func verifyBackingScale(externalID: UInt32, config: PresetConfig) {}
    func rebuildMenu() {}
SWIFT
sed -En '/^    (@objc )?func (handleDisplayConfigurationChange|applyPreset|assessDisplayStateAfterWake|restorePreset|createVirtualDisplayAsync|performMirror)\(/,/^    }/ { s/@objc //; p; }' Sources/HiDPIDisplayApp.swift
echo '}'
sed -n '/^struct PresetConfig {/,/^}/p; /^let presetConfigs:/,/^]/p' Sources/HiDPIDisplayApp.swift
cat <<'SWIFT'
var failures = 0, checks = 0
for wake in [true, false] {
    for change in ["stable", "offline", "rate", "grid", "manual", "fractional", "unknown", "lost size", "superseded"] {
        checks += 1
        DispatchQueue.pending = []
        let manager = VirtualDisplayManager.shared()
        manager.pinned = nil
        manager.destroyed = nil
        UserDefaults.autoApply = change != "manual"
        let app = Setup()
        if change == "unknown" { app.size = nil }
        let preset = "g9-57-4800x1350"
        if wake {
            app.assessDisplayStateAfterWake(preset: preset, attempt: 1, generation: 0)
        } else {
            app.applyPreset(NSMenuItem(representedObject: preset))
        }
        DispatchQueue.advance()
        precondition(app.currentVirtualID == 42 && manager.created == 120)
        switch change {
        case "fractional": app.rate = 119.88
        case "lost size": app.size = nil
        case "offline": app.online = false
        case "rate", "manual": app.rate = 60
        case "grid": app.size = CGSize(width: 5120, height: 1440)
        case "superseded": app.setupGeneration += 1
        default: break
        }
        DispatchQueue.advance()
        var ok: Bool
        switch change {
        case "stable", "fractional", "unknown": ok = manager.pinned == 120 && app.isActive && manager.destroyed == nil
        case "superseded": ok = manager.pinned == nil && manager.destroyed == nil
        default: ok = manager.pinned == nil && manager.destroyed == 42 && app.wasDisconnected == UserDefaults.autoApply && !app.isSettingUp
        }
        if ok && manager.destroyed != nil {
            app.online = true
            app.size = CGSize(width: 7680, height: 2160)
            app.handleDisplayConfigurationChange()
            for _ in 0..<6 where !DispatchQueue.pending.isEmpty { DispatchQueue.advance() }
            if UserDefaults.autoApply {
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
print("\(failures) failures in \(checks) mirror transition checks")
exit(failures == 0 ? 0 : 1)
SWIFT
} | swift -
