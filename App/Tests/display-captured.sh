#!/bin/bash
# Asks the real VDMDisplayIsCaptured() about IDs that are not a display. macOS answers -1 for them,
# and that must not count as captured: the app would wait for an app that does not exist.
# It only reads. No display and no setting of this Mac changes.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
{
    echo '#import <CoreGraphics/CoreGraphics.h>'
    echo '#import <Foundation/Foundation.h>'
    echo '#import <dlfcn.h>'
    sed -n '/^typedef boolean_t (\*CGDisplayIsCapturedFn)/p; /^BOOL VDMDisplayIsCaptured(/,/^}/p' Sources/VirtualDisplayManager.m
    cat <<'MAIN'
int main(void) {
    int failures = 0, checks = 0;
    CGDirectDisplayID online[32], ids[] = {kCGNullDirectDisplay, 2, 77, 0x2B2B2B2B, UINT32_MAX};
    uint32_t count = 0;
    CGGetOnlineDisplayList(32, online, &count);
    for (size_t i = 0; i < sizeof(ids) / sizeof(ids[0]); i++) {
        BOOL isDisplay = NO;
        for (uint32_t n = 0; n < count; n++) isDisplay = isDisplay || online[n] == ids[i];
        if (isDisplay) continue;
        checks++;
        if (VDMDisplayIsCaptured(ids[i])) { failures++; printf("FAIL: %u is not a display, and it counts as captured\n", ids[i]); }
    }
    printf("%d failures in %d checks with IDs that are not a display\n", failures, checks);
    return failures ? 1 : 0;
}
MAIN
} > "$work/main.m"
clang -fno-objc-arc -framework CoreGraphics -framework Foundation -o "$work/captured" "$work/main.m"
"$work/captured"
