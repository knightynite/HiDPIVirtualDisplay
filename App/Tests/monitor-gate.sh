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
print("\(failures) failures in \(cases.count) monitor gate checks")
exit(failures == 0 ? 0 : 1)
SWIFT

swiftc -O -o "$tmp/gate" Sources/MonitorTools.swift "$tmp/main.swift"
"$tmp/gate"
