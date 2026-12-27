#!/bin/bash
# Runs the display code of the app with simulated displays: dropouts, a second monitor, sleep and
# wake, and the places of the other displays. It does not touch a display or a setting of this Mac.
#   Tests/displays.sh               all cases
#   Tests/displays.sh "lid" -v      the cases whose names start with "lid", with the log
#   Tests/displays.sh --as-measured     only the pattern that follows the logs of a Mac with a G9
#   Tests/displays.sh --keep-released   as if macOS kept a released virtual display until the app
#                                       ends. It does not (measured on macOS 27), so this may fail
# APP_SOURCE can name another HiDPIDisplayApp.swift, for example the one of an older version. The
# MonitorTools.swift next to it belongs to it.
set -euo pipefail
cd "$(dirname "$0")/.."
source="${APP_SOURCE:-Sources/HiDPIDisplayApp.swift}"
tools="$(dirname "$source")/MonitorTools.swift"
[ -f "$tools" ] || { echo "There is no MonitorTools.swift next to $source" >&2; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

functions="suppressArrangementSaving lookForWaitingMonitor lookForNewConnection screensDidWake noteDisconnect periodicDisplayCheck handleWakeFromSleep
assessDisplayStateAfterWake waitForMonitor forgetFailedSetups displayIsOnline ensureMirrorIntact logReturnedPanel scheduleAdaptiveSyncRepin pollAdaptiveSyncRepin
repinIfDeepMirrorFormed reassertPreferencesAfterSetup handleDisplayConfigurationChange findRealPhysicalMonitor handleDroppedMirror
hasOrphanedVirtualDisplay scheduleDisconnectConfirmation endMirrorOnOtherDisplays confirmDisconnect anotherAppHoldsADisplay restoreLater lookForWaitingPreset waitsForOtherApp rebuildAfterFailedMirror cleanupAfterDisconnect disableHiDPIForDisconnect
checkAndRestoreFromCrash migratePresetName restorePreset saveCurrentPreset clearSavedPreset cleanupStaleState
applicationWillTerminate checkCurrentState applyHDRPreference displayFingerprint displaysNextTo arrangementKey
currentArrangementKey savedArrangements displaysChangedToKnownSet saveCurrentDisplayArrangement scheduleSaveDisplayArrangement
scheduleArrangementRestore monitorShowsVirtualDisplay virtualDisplayHasPresetSize restoreArrangementWhenPanelModeIsOurs
restoreArrangementNow restoreDisplayArrangement setMainDisplay applyPrimaryDisplayPreference stopWaitingForMonitor applyPreset applyCustomConfig applyPickedPreset takeTheG9 isG9 hasShapeOfG9 monitorContext toggleAutoApply savedPresetIsOff
disableHiDPISync notchMenuBarWanted applyPanelOwnMode removeDisplayOfReplacedSetup createVirtualDisplayAsync performMirror panelStillMatches isAnotherMonitor finishSetup findExternalDisplay monitorIdentity identityIsReadable saveMonitor saveMonitorFingerprint
displayMatchesSavedFingerprint matches savedMonitor isComplete canBeTheSame together completeSavedMonitor hasSizeOfSavedMonitor isSavedMonitorOnAnotherCable sizeOfSavedMonitor bothHaveShapeOfG9
noteOtherMonitors wasSeenWith wasNextToTheMonitor pair displaysWithoutIdentity displayIsExactlyTheSavedOne canHoldMirror connectedMonitorMatchesSavedPreset disableHiDPIAction quitApp"

{
    cat Tests/displays/world.swift
    echo "    // ---- from the app"
    sed -n '/^    private let k[A-Za-z]*Key = /p; /^    private let maxMirrorRetries = /p; /^    enum ArrangementRestore /p' "$source"
    echo "    func launch() {"
    sed -n '/^        \/\/ Restore wasDisconnected state from UserDefaults/,/^        \/\/ Check for updates in background/p' "$source"
    echo "    }"
    echo "    func startOfRelaunch(planned: Bool) {"
    sed -n '/^    func relaunchApp(planned/,/^    }/ { /if planned {/p; }' "$source"
    echo "    }"
    for name in $functions ${APP_SOURCE:+restoreAfterOtherApp}; do     # and one that only older versions have
        code="$(sed -En "/^    (@objc |private )?func $name\(/,/^    }/ { s/@objc //; s/CGDisplayCopyDisplayMode\(/DisplayMode(/; p; }" "$source")"
        if [ -n "$code" ]; then echo "$code"
        elif [ -z "${APP_SOURCE:-}" ]; then echo "Function $name is not in $source" >&2; exit 1; fi
    done
    echo "}"
    sed -n '/^struct MonitorContext {/,/^}/p' "$tools"
    echo "extension StatusWindowController {"
    sed -n '/^class StatusWindowController {/,/^}/ { /^    func show(message/,/^    }/p; /^    func hide(after/,/^    }/p; }' "$source"
    echo "}"
    grep -q 'func screensDidWake()' "$source" && echo 'func wakeScreens() { World.app?.screensDidWake() }' || echo 'func wakeScreens() { World.app?.screensAsleep = false }'
    grep -q 'func savedPresetIsOff()' "$source" || echo 'extension App { func savedPresetIsOff() -> Bool { presetWaitsForOtherApp } }'
    sed -n '/^struct PresetConfig {/,/^}/p; /^let presetConfigs:/,/^]/p; /^func isOurVirtualDisplay(/,/^}/p' "$source"
    cat Tests/displays/cases.swift
} > "$work/main.swift"
swiftc -parse-as-library -Onone -suppress-warnings -o "$work/displays" "$work/main.swift"
"$work/displays" "$@"
