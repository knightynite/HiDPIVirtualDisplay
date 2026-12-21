#!/bin/bash
# The Monitor Controls menu is for a Samsung G9 only. This runs the function
# that decides it against made-up monitors.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/main.swift" <<'SWIFT'
import Foundation

let cases: [(String, UInt32, UInt32, Int, Int, Bool)] = [
    ("57 inch G9, DisplayPort ID, native 7680x2160", 0x4C2D, 0x7476, 7680, 2160, true),
    ("57 inch G9, HDMI ID, native size not offered", 0x4C2D, 0x73D0, 3840, 2160, true),
    ("49 inch G9, unknown ID, native 5120x1440", 0x4C2D, 0x1111, 5120, 1440, true),
    ("Samsung 4K monitor", 0x4C2D, 0x1111, 3840, 2160, false),
    ("Samsung 34 inch ultrawide", 0x4C2D, 0x2222, 3440, 1440, false),
    ("LG 49 inch, 5120x1440", 0x1E6D, 0x5BEF, 5120, 1440, false),
    ("Dell 8K", 0x10AC, 0x4000, 7680, 4320, false),
    ("LG with a product ID of the G9", 0x1E6D, 0x7476, 3840, 2160, false),
    ("Apple built-in display", 0x0610, 0xA05F, 3456, 2234, false),
    ("no monitor", 0, 0, 0, 0, false),
]
var failures = 0
for (name, vendor, model, width, height, expected) in cases {
    let got = MonitorContext.isG9Panel(vendor: vendor, model: model, nativeWidth: width, nativeHeight: height)
    if got != expected {
        failures += 1
        print("FAIL \(name): isG9 \(got), expected \(expected)")
    }
}
var checks = cases.count

// A preset is on a saved G9 (the mirror), and the size that the app keeps for it
// is 7680x2160. The check uses the saved identity only when macOS cannot read the
// vendor of the panel. A monitor of another make that reads correctly must fail.
let saved: (UInt32?, UInt32?) = (0x4C2D, 0x7476)
let gateCases: [(String, UInt32, UInt32, Bool, UInt32?, UInt32?, Bool)] = [
    ("mirrored G9 reads correctly", 0x4C2D, 0x7476, true, saved.0, saved.1, true),
    ("mirrored G9 is offline, vendor 0", 0, 0, true, saved.0, saved.1, true),
    ("mirrored G9 is offline, vendor unknown", 0x756E6B6E, 0, true, saved.0, saved.1, true),
    ("mirrored G9 is not in the list", 0xFFFFFFFF, 0xFFFFFFFF, true, saved.0, saved.1, true),
    ("the mirror is on an LG monitor, saved G9", 0x1E6D, 0x5BEF, true, saved.0, saved.1, false),
    ("the mirror is on a Dell monitor, saved G9", 0x10AC, 0x4000, true, saved.0, saved.1, false),
    ("unreadable vendor, nothing saved", 0, 0, true, nil, nil, false),
    ("unreadable vendor, no mirror, saved G9", 0, 0, false, saved.0, saved.1, false),
]
for (name, vendor, model, mirrored, savedVendor, savedModel, expected) in gateCases {
    checks += 1
    let gate = MonitorContext.gateIdentity(liveVendor: vendor, liveModel: model, mirrored: mirrored,
                                           savedVendor: savedVendor, savedModel: savedModel)
    let got = MonitorContext.isG9Panel(vendor: gate.vendor, model: gate.model, nativeWidth: 7680, nativeHeight: 2160)
    if got != expected {
        failures += 1
        print("FAIL \(name): isG9 \(got), expected \(expected)")
    }
}

// Which EDID the DDC connection accepts: (EDID vendor, EDID model, asked vendor, asked model).
let edidCases: [(String, UInt32, UInt32, UInt32, UInt32, DDCControl.EDIDMatch)] = [
    ("the G9 that was asked for", 0x4C2D, 0x73D0, 0x4C2D, 0x73D0, .exact),
    ("the 57-inch G9 under another of its product IDs", 0x4C2D, 0x7476, 0x4C2D, 0x73D0, .otherG9ID),
    ("the 57-inch G9 after its product ID changed, saved 0x7476", 0x4C2D, 0x747A, 0x4C2D, 0x7476, .otherG9ID),
    ("a Samsung monitor with an unknown product ID, asked for by that ID", 0x4C2D, 0x7100, 0x4C2D, 0x7100, .exact),
    ("a 57-inch G9 ID in the EDID, another Samsung model was asked for", 0x4C2D, 0x7476, 0x4C2D, 0x7100, .none),
    ("an LG monitor that was asked for", 0x1E6D, 0x5BEF, 0x1E6D, 0x5BEF, .none),
    ("an LG monitor, panel not named", 0x1E6D, 0x5BEF, 0, 0, .none),
    ("a Samsung monitor, panel not named", 0x4C2D, 0x73D0, 0, 0, .none),
    ("a Samsung monitor of another model, the saved G9 was asked for", 0x4C2D, 0x7100, 0x4C2D, 0x7476, .none),
    ("the G9 on DisplayPort, asked for by its saved identity", 0x4C2D, 0x7476, 0x4C2D, 0x7476, .exact),
    ("a Samsung monitor, vendor not in the list", 0x4C2D, 0x73D0, 0xFFFFFFFF, 0xFFFFFFFF, .none),
]
for (name, edidVendor, edidModel, vendor, model, expected) in edidCases {
    checks += 1
    let got = DDCControl.edidMatch(edidVendor: edidVendor, edidModel: edidModel, vendor: vendor, model: model)
    if got != expected {
        failures += 1
        print("FAIL \(name): \(got), expected \(expected)")
    }
}

// Which of the connected EDIDs gets the commands: (name, EDIDs in the order the system lists them, asked model, index).
let samsung: UInt32 = 0x4C2D
let pickCases: [(String, [(vendor: UInt32, model: UInt32)], UInt32, UInt32, Int?)] = [
    ("one G9 on two cables, DisplayPort listed first, the mirror is on HDMI",
     [(samsung, 0x7476), (samsung, 0x73D0)], samsung, 0x73D0, 1),
    ("one G9 on two cables, HDMI listed first, the mirror is on HDMI",
     [(samsung, 0x73D0), (samsung, 0x7476)], samsung, 0x73D0, 0),
    ("one G9 on two cables, the mirror is on DisplayPort",
     [(samsung, 0x7476), (samsung, 0x73D0)], samsung, 0x7476, 0),
    ("the same ID after two other 57-inch G9 IDs",
     [(samsung, 0x747A), (samsung, 0x7476), (samsung, 0x73D0)], samsung, 0x73D0, 2),
    ("one G9 whose product ID changed since the save",
     [(samsung, 0x7476)], samsung, 0x747A, 0),
    ("an LG monitor and the G9 under another product ID",
     [(0x1E6D, 0x5BEF), (samsung, 0x7476)], samsung, 0x73D0, 1),
    ("an LG monitor and a Samsung monitor of another model",
     [(0x1E6D, 0x5BEF), (samsung, 0x7100)], samsung, 0x73D0, nil),
    ("two cables, panel not named",
     [(samsung, 0x7476), (samsung, 0x73D0)], 0, 0, nil),
    ("no external EDID", [], samsung, 0x73D0, nil),
    ("two EDIDs with the same ID: the first one",
     [(samsung, 0x73D0), (samsung, 0x73D0)], samsung, 0x73D0, 0),
    ("two other 57-inch G9 IDs and no same ID: the first one",
     [(samsung, 0x7476), (samsung, 0x73D0)], samsung, 0x747A, 0),
    ("an LG EDID with the model number of the G9, then the G9",
     [(0x1E6D, 0x73D0), (samsung, 0x73D0)], samsung, 0x73D0, 1),
    ("an LG EDID with the model number of the G9, alone",
     [(0x1E6D, 0x73D0)], samsung, 0x73D0, nil),
    ("the G9, asked for with the vendor of another make",
     [(samsung, 0x73D0)], 0x1E6D, 0x73D0, nil),
]
for (name, edids, vendor, model, expected) in pickCases {
    checks += 1
    let got = DDCControl.pickEDID(edids, vendor: vendor, model: model)
    if got != expected {
        failures += 1
        print("FAIL \(name): index \(String(describing: got)), expected \(String(describing: expected))")
    }
}
print("\(failures) failures in \(checks) monitor gate checks")
exit(failures == 0 ? 0 : 1)
SWIFT

swiftc -O -o "$tmp/gate" Sources/MonitorTools.swift "$tmp/main.swift"
"$tmp/gate"
