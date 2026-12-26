#!/bin/bash
# The notch menu bar option, as far as it runs without a display. Stand-ins take
# the place of the private classes, so nothing here makes or changes a display.
#  1. the rule for our own displays, in Swift and in Objective-C, and that every place uses it
#  2. the manager: what it asks for, and the normal display after each failed step
#  3. the menu row and the restart, for each state of the app
#  4. the mode of the virtual display: the log line, and the correction of a wrong mode
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Every place in the app asks the rule. Only the rule itself compares the vendor.
if grep -nE '[=!]= *0x1234' Sources/*.swift Sources/*.m | grep -vE ':    if \(?vendor == 0x1234'; then
    echo "FAIL these lines compare the vendor with 0x1234, use isOurVirtualDisplay() or VDMIsOurVirtualDisplay()"
    exit 1
fi

# The HiDPI presets of the app: name, pixels, PPI.
sed -nE 's/.*PresetConfig\(name: ("[^"]+"), width: ([0-9]+), height: ([0-9]+),.*ppi: ([0-9]+), hiDPI: true.*/{ @\1, \2, \3, \4 },/p' \
    Sources/HiDPIDisplayApp.swift > "$tmp/presets.inc"

cat > "$tmp/manager.m" <<'OBJC'
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

// What macOS reports for the display in the rule test.
static uint32_t vendor, model, serial;
static boolean_t builtin;
static uint32_t TestVendor(CGDirectDisplayID d) { return vendor; }
static uint32_t TestModel(CGDirectDisplayID d) { return model; }
static uint32_t TestSerial(CGDirectDisplayID d) { return serial; }
static boolean_t TestBuiltin(CGDirectDisplayID d) { return builtin; }
static Class TestClass(NSString *name);
static Class RealClass(NSString *name) { return NSClassFromString(name); }

// The method that has other types on this macOS, and these types.
static NSString *retyped;
static const char *otherTypes;
static const char *TestTypes(Method method) {
    return [NSStringFromSelector(method_getName(method)) isEqual:retyped] ? otherTypes : method_getTypeEncoding(method);
}
// @available in the code below calls this function, because the app supports macOS 12.
static BOOL macOS14;
int32_t __isPlatformVersionAtLeast(uint32_t platform, uint32_t major, uint32_t minor, uint32_t patch) { return !macOS14 || major <= 14; }

#define CGDisplayVendorNumber TestVendor
#define CGDisplayModelNumber TestModel
#define CGDisplaySerialNumber TestSerial
#define CGDisplayIsBuiltin TestBuiltin
#define NSClassFromString TestClass
#define method_getTypeEncoding TestTypes
#define CGVirtualDisplay TestNormalDisplay
#define CGVirtualDisplayDescriptor TestNormalDescriptor
#define CGVirtualDisplaySettings TestNormalSettings
#define CGVirtualDisplayMode TestNormalMode
#define NSLog(...)
#include "VirtualDisplayManager.m"

static NSMutableArray *made;      // each object and call, in order
static NSString *failing;         // the step that fails, "" for none
static NSString *missing;         // the class or method that this macOS does not have
static BOOL realClasses;          // look at the classes of this macOS (never used to make anything)
static int alive, lookups;        // stand-ins for SkyLight objects that exist, class lookups
static double ppiSeen;
#define MADE(...) [made addObject:[NSString stringWithFormat:__VA_ARGS__]]

@interface TestPart : NSObject
@end
@implementation TestPart
- (instancetype)init { alive++; return [super init]; }
- (void)dealloc { alive--; [super dealloc]; }
+ (BOOL)instancesRespondToSelector:(SEL)selector {
    return ![NSStringFromSelector(selector) isEqual:missing] && [super instancesRespondToSelector:selector];
}
- (instancetype)step:(NSString *)step error:(NSError **)error {
    if ([failing isEqual:step]) {
        if (error) *error = [NSError errorWithDomain:@"test" code:1000 userInfo:nil];
        [self release];
        return nil;
    }
    if ([failing isEqual:[step stringByAppendingString:@" raises"]]) {
        [self release];
        [NSException raise:NSGenericException format:@"%@", step];
    }
    return self;
}
@end

@interface TestConfiguration : TestPart
@end
@implementation TestConfiguration
- (instancetype)initWithName:(NSString *)name vendorID:(uint64_t)v productID:(uint64_t)p serialNumber:(uint64_t)s
           sizeInMillimeters:(struct SLVSizeFloat)mm maximumSizeInPixels:(struct SLVSizeInt)px
              chromaticities:(struct SLVChromaticities)c error:(NSError **)error {
    MADE(@"configuration %@ %llx %llx %llx, %.1fx%.1f mm, %ux%u px, white %.4f", name, v, p, s, mm.width, mm.height, px.width, px.height, c.white.x);
    ppiSeen = hypot(px.width, px.height) / (hypot(mm.width, mm.height) / 25.4);
    return [[self init] step:@"configuration" error:error];
}
- (void)setSubtype:(uint64_t)subtype { MADE(@"subtype %llu", subtype); }
@end

@interface TestMode : TestPart { @public struct SLVSizeInt points; }
@end
@implementation TestMode
- (instancetype)initWithSizeInPixels:(struct SLVSizeInt)px sizeInPoints:(struct SLVSizeInt)pt refreshRate:(float)rate error:(NSError **)error {
    MADE(@"mode %ux%u px, %ux%u points, %.0f Hz", px.width, px.height, pt.width, pt.height, rate);
    points = pt;
    return [[self init] step:pt.width == px.width ? @"native mode" : @"HiDPI mode" error:error];
}
@end

@interface TestSettings : TestPart
@end
@implementation TestSettings
- (instancetype)initWithNativeMode:(TestMode *)native preferredMode:(TestMode *)preferred optionalModes:(NSArray *)optional
                         rotations:(uint64_t)rotations error:(NSError **)error {
    MADE(@"settings native %u preferred %u of %lu", native->points.width, preferred->points.width, optional.count);
    return [[self init] step:@"settings" error:error];
}
@end

@interface TestDisplay : TestPart
@end
@implementation TestDisplay
- (instancetype)initWithConfiguration:(id)config error:(NSError **)error {
    MADE(@"display");
    return [[self init] step:@"display" error:error];
}
- (BOOL)applySettings:(id)settings error:(NSError **)error {
    MADE(@"apply");
    if ([failing isEqual:@"apply raises"]) [NSException raise:NSGenericException format:@"apply"];
    if ([failing isEqual:@"apply"] && error) *error = [NSError errorWithDomain:@"test" code:1000 userInfo:nil];
    return ![failing isEqual:@"apply"];
}
- (uint32_t)displayID { return [failing isEqual:@"display ID"] ? 0 : 7; }
- (void)destroy { MADE(@"destroy"); }
@end

static Class TestClass(NSString *name) {
    lookups++;
    if (realClasses) return RealClass(name);
    if ([name isEqual:missing]) return Nil;
    return @{ @"SLVirtualDisplayConfiguration": [TestConfiguration class], @"SLVirtualDisplayMode": [TestMode class],
              @"SLVirtualDisplaySettings": [TestSettings class], @"SLVirtualDisplay": [TestDisplay class] }[name];
}

// The normal display.
@implementation TestNormalMode
@synthesize width, height, refreshRate;
- (instancetype)initWithWidth:(unsigned int)w height:(unsigned int)h refreshRate:(double)r {
    if ((self = [super init])) { width = w; height = h; refreshRate = r; }
    return self;
}
@end
@implementation TestNormalSettings
- (instancetype)init { return [super init]; }
@end
@implementation TestNormalDescriptor
- (instancetype)init { return [super init]; }
@end
@implementation TestNormalDisplay
- (instancetype)initWithDescriptor:(TestNormalDescriptor *)d {
    MADE(@"normal display %@ %x %x %x, %.1fx%.1f mm, %ux%u px, white %.4f", d.name, d.vendorID, d.productID, d.serialNum,
         d.sizeInMillimeters.width, d.sizeInMillimeters.height, d.maxPixelsWide, d.maxPixelsHigh, d.whitePoint.x);
    return [super init];
}
- (BOOL)applySettings:(TestNormalSettings *)s {
    TestNormalMode *mode = s.modes.firstObject;
    MADE(@"normal settings HiDPI %u, %lu mode, %ux%u, %.0f Hz", s.hiDPI, s.modes.count, mode.width, mode.height, mode.refreshRate);
    return YES;
}
- (unsigned int)displayID { return 42; }
- (unsigned int)hiDPI { return 1; }
- (NSArray *)modes { return @[]; }
@end

static int failures, checks;
static void check(BOOL ok, NSString *what) {
    checks++;
    if (ok) return;
    failures++;
    printf("FAIL %s\n", what.UTF8String);
}

static CGDirectDisplayID create(BOOL option, NSString *name, unsigned width, unsigned height, unsigned ppi) {
    CGDirectDisplayID displayID;
    [made removeAllObjects];
    lookups = 0;
    @autoreleasepool {
        VirtualDisplayManager *manager = [VirtualDisplayManager sharedManager];
        manager.notchMenuBarEnabled = option;
        displayID = [manager createVirtualDisplayWithWidth:width height:height ppi:ppi hiDPI:YES name:name refreshRate:120 matchingDisplay:0];
    }
    return displayID;
}

int main(void) {
    @autoreleasepool {
        made = [[NSMutableArray alloc] init];
        failing = missing = @"";
        vendor = 0x4C2D;   // no monitor of this Mac has product 0, so the colors are the sRGB ones

        // 1. Only the notch display gets another answer than from the rule of 1.3.0.
        const uint32_t vendors[] = { 0, 0x0610, 0x1234, 0x4C2D, 0x756E6B6E, 0xFFFFFFFF };
        const uint32_t models[] = { 0, 0x0F92, 0x0F93, 0x5678, 0x7476, 0xFFFFFFFF };
        const uint32_t serials[] = { 0, 0x4731, 0x4870, 0x4871, 0x4872, 0xFFFFFFFF };
        int others = 0;
        for (int v = 0; v < 6; v++) for (int m = 0; m < 6; m++) for (int s = 0; s < 6; s++) for (int b = 0; b < 2; b++) {
            vendor = vendors[v]; model = models[m]; serial = serials[s]; builtin = b;
            BOOL notch = vendor == 0x0610 && model == 0x0F93 && serial == 0x4871 && !builtin;
            if (VDMIsOurVirtualDisplay(1) != (vendor == 0x1234)) others++;
            if (notch) check(VDMIsOurVirtualDisplay(1), @"Objective-C: the notch display is ours");
        }
        check(others == 1, [NSString stringWithFormat:@"Objective-C: %d displays with another answer than in 1.3.0, expected 1", others]);
        vendor = 0x4C2D; model = serial = 0; builtin = 0;

        // 2. The manager.
        VirtualDisplayManager *manager = [VirtualDisplayManager sharedManager];
        NSArray *normal = @[ @"normal display G9-57-5120 1234 5678 4731, 1857.8x522.5 mm, 10240x2880 px, white 0.3127",
                             @"normal settings HiDPI 1, 1 mode, 5120x1440, 120 Hz" ];
        NSArray *notch = @[ @"configuration G9-57-5120 610 f93 4871, 928.9x261.3 mm, 10240x2880 px, white 0.3127", @"subtype 1665",
                            @"mode 10240x2880 px, 10240x2880 points, 120 Hz", @"mode 10240x2880 px, 5120x1440 points, 120 Hz",
                            @"settings native 10240 preferred 5120 of 2", @"display", @"apply" ];

        check(create(NO, @"G9-57-5120", 10240, 2880, 140) == 42 && [made isEqual:normal] && lookups == 0 &&
              !manager.notchDisplayInUse && !manager.notchFailure,
              [NSString stringWithFormat:@"option off: %@", made]);

        check(create(YES, @"G9-57-5120", 10240, 2880, 140) == 7 && [made isEqual:notch] && manager.notchDisplayInUse &&
              !manager.notchFailure && manager.currentDisplayID == 7,
              [NSString stringWithFormat:@"option on: %@ (%@)", made, manager.notchFailure]);
        check(alive == 5, [NSString stringWithFormat:@"option on: the manager keeps %d of the 5 objects", alive]);
        [made removeAllObjects];
        @autoreleasepool { [manager destroyVirtualDisplay:7]; }
        check([made isEqual:@[@"destroy"]] && alive == 0 && !manager.notchDisplayInUse && manager.currentDisplayID == 0,
              [NSString stringWithFormat:@"remove: %@, %d objects left", made, alive]);

        // A second create without a remove in between: the first display goes away before the second comes.
        create(YES, @"G9-57-5120", 10240, 2880, 140);
        create(YES, @"G9-57-5120", 10240, 2880, 140);
        check(alive == 5 && [made.firstObject isEqual:@"destroy"], @"second create: the first display is still there");

        // Each step fails once, with an error and with an exception.
        NSArray *steps = @[ @"configuration", @"native mode", @"HiDPI mode", @"settings", @"display", @"apply", @"display ID",
                            @"configuration raises", @"native mode raises", @"HiDPI mode raises", @"settings raises", @"display raises", @"apply raises" ];
        for (NSString *step in steps) {
            failing = step;
            CGDirectDisplayID displayID = create(YES, @"G9-57-5120", 10240, 2880, 140);
            NSArray *last = [made subarrayWithRange:NSMakeRange(made.count - 2, 2)];
            check(displayID == 42 && [last isEqual:normal] && alive == 0 && !manager.notchDisplayInUse &&
                  manager.notchFailure.length > 0 && manager.currentDisplayID == 42,
                  [NSString stringWithFormat:@"%@: display %u, %d objects left, reason %@, %@", step, displayID, alive, manager.notchFailure, made]);
        }
        failing = @"";
        check(create(NO, @"G9-57-5120", 10240, 2880, 140) == 42 && !manager.notchFailure,
              @"option off after a failed step: the old reason is still there");

        // A macOS without one of the classes or methods.
        for (NSString *part in @[ @"SLVirtualDisplayConfiguration", @"SLVirtualDisplayMode", @"SLVirtualDisplaySettings", @"SLVirtualDisplay",
                                  @"initWithName:vendorID:productID:serialNumber:sizeInMillimeters:maximumSizeInPixels:chromaticities:error:",
                                  @"setSubtype:", @"initWithSizeInPixels:sizeInPoints:refreshRate:error:",
                                  @"initWithNativeMode:preferredMode:optionalModes:rotations:error:", @"initWithConfiguration:error:",
                                  @"applySettings:error:", @"displayID", @"destroy" ]) {
            missing = part;
            CGDirectDisplayID displayID = create(YES, @"G9-57-5120", 10240, 2880, 140);
            check(displayID == 42 && [made isEqual:normal] && [manager.notchFailure containsString:part] &&
                  ![VirtualDisplayManager notchMenuBarAvailable],
                  [NSString stringWithFormat:@"no %@: display %u, reason %@, %@", part, displayID, manager.notchFailure, made]);
        }
        missing = @"";
        check([VirtualDisplayManager notchMenuBarAvailable], @"all classes and methods are there, and the option is not");

        // The methods with the types that macOS 27 has, and with one type changed.
        const struct { NSString *method; const char *macOS27, *changed; } types[] = {
            { @"initWithName:vendorID:productID:serialNumber:sizeInMillimeters:maximumSizeInPixels:chromaticities:error:",
              "@104@0:8@16Q24Q32Q40{?=ff}48{?=II}56{?={?=ff}{?=ff}{?=ff}{?=ff}}64^@96",
              "@112@0:8@16Q24Q32Q40{CGSize=dd}48{?=II}64{?={?=ff}{?=ff}{?=ff}{?=ff}}72^@104" },
            { @"setSubtype:", "v24@0:8Q16", "v24@0:8@16" },
            { @"initWithSizeInPixels:sizeInPoints:refreshRate:error:", "@44@0:8{?=II}16{?=II}24f32^@36", "@48@0:8{?=II}16{?=II}24d32^@40" },
            { @"initWithNativeMode:preferredMode:optionalModes:rotations:error:", "@56@0:8@16@24@32Q40^@48", "@56@0:8@16@24@32@40^@48" },
            { @"initWithConfiguration:error:", "@32@0:8@16^@24", "@40@0:8@16@24^@32" },
            { @"applySettings:error:", OBJC_BOOL_IS_BOOL ? "B32@0:8@16^@24" : "c32@0:8@16^@24", "v32@0:8@16^@24" },
            { @"displayID", "I16@0:8", "@16@0:8" },
            { @"destroy", "v16@0:8", "v24@0:8@?16" },
        };
        for (int i = 0; i < 8; i++) {
            retyped = types[i].method;
            otherTypes = types[i].macOS27;
            check(!VDMNotchMissingPart(), [NSString stringWithFormat:@"types of macOS 27: %@", VDMNotchMissingPart()]);
            otherTypes = types[i].changed;
            CGDirectDisplayID displayID = create(YES, @"G9-57-5120", 10240, 2880, 140);
            check(displayID == 42 && [made isEqual:normal] && [manager.notchFailure containsString:retyped] &&
                  ![VirtualDisplayManager notchMenuBarAvailable],
                  [NSString stringWithFormat:@"%@ with %s: display %u, reason %@, %@", retyped, otherTypes, displayID, manager.notchFailure, made]);
        }
        retyped = @"setSubtype:";
        otherTypes = "v24@0:8q16";
        check([VirtualDisplayManager notchMenuBarAvailable], @"a signed number in place of an unsigned one: the option is not there");
        retyped = nil;

        macOS14 = YES;
        check(create(YES, @"G9-57-5120", 10240, 2880, 140) == 42 && [made isEqual:normal] && lookups == 0 &&
              ![VirtualDisplayManager notchMenuBarAvailable], [NSString stringWithFormat:@"macOS 14: %@, %d class lookups", made, lookups]);
        macOS14 = NO;

        // SkyLight marks a display as HiDPI above 160 pixels per inch.
        const struct { NSString *name; unsigned width, height, ppi; } presets[] = {
#include "presets.inc"
        };
        int count = sizeof(presets) / sizeof(presets[0]);
        check(count > 20, @"the presets were not found in the source");
        for (int i = 0; i < count; i++) {
            ppiSeen = 0;
            create(YES, presets[i].name, presets[i].width, presets[i].height, presets[i].ppi);
            check(ppiSeen > 160, [NSString stringWithFormat:@"%@: %.0f pixels per inch", presets[i].name, ppiSeen]);
        }

        realClasses = YES;
        NSString *here = VDMNotchMissingPart();
        printf("%d failures in %d checks of the rule and the manager. The real classes: %s\n", failures, checks,
               here ? here.UTF8String : "all there on this macOS");
    }
    return failures ? 1 : 0;
}
OBJC
clang -mmacosx-version-min=12.0 -fno-objc-arc -fobjc-arc-exceptions -Wno-objc-method-access -I Sources -I "$tmp" "$tmp/manager.m" \
    -framework AppKit -framework CoreGraphics -framework IOKit -o "$tmp/manager"
"$tmp/manager"

{
cat <<'SWIFT'
import AppKit

// What macOS reports for the display in the rule test. These hide the CoreGraphics functions.
var vendor: UInt32 = 0, model: UInt32 = 0, serial: UInt32 = 0, builtin: Int32 = 0
func CGDisplayVendorNumber(_ id: UInt32) -> UInt32 { vendor }
func CGDisplayModelNumber(_ id: UInt32) -> UInt32 { model }
func CGDisplaySerialNumber(_ id: UInt32) -> UInt32 { serial }
func CGDisplayIsBuiltin(_ id: UInt32) -> Int32 { builtin }

// The modes of the virtual display. The code from the app gets these names in place of the
// CoreGraphics ones, so it cannot reach a display of this Mac.
struct TestDisplayMode { let width, height, pixelWidth, pixelHeight: Int }
var currentMode: TestDisplayMode?
func TestDisplayCopyDisplayMode(_ id: UInt32) -> TestDisplayMode? { currentMode }
func TestDisplayCopyAllDisplayModes(_ id: UInt32, _ options: CFDictionary) -> Any? {
    [(10240, 2880, 10240), (5120, 1440, 5120), (5120, 1440, 10240)].map {
        TestDisplayMode(width: $0.0, height: $0.1, pixelWidth: $0.2, pixelHeight: $0.2 * 9 / 32)
    }
}
func TestBeginDisplayConfiguration(_ config: inout CGDisplayConfigRef?) -> CGError { .success }
var newMode: TestDisplayMode?, captured = false      // captured: another app holds a display, and macOS refuses the change
func TestConfigureDisplayWithDisplayMode(_ config: CGDisplayConfigRef?, _ id: UInt32, _ mode: TestDisplayMode, _ options: CFDictionary?) { newMode = mode }
func TestCompleteDisplayConfiguration(_ config: CGDisplayConfigRef?, _ option: CGConfigureOption) -> CGError {
    if captured { return .cannotComplete }
    currentMode = newMode
    return .success
}
struct NSScreen {
    static var screens: [NSScreen] = []
    let deviceDescription: [NSDeviceDescriptionKey: Any], safeAreaInsets: NSEdgeInsets
}

var logged: [String] = []
func debugLog(_ message: String) { logged.append(message) }
struct UserDefaults {
    static let standard = Self()
    static var option = false
    func bool(forKey key: String) -> Bool { key == "notch" && Self.option }
    func set(_ value: Bool, forKey key: String) { Self.option = value }
}
struct DispatchQueue {
    static let main = Self()
    static var waits = false, pending: [() -> Void] = []
    func asyncAfter(deadline: DispatchTime, execute: @escaping () -> Void) { if Self.waits { Self.pending.append(execute) } else { execute() } }
}
final class StatusWindowController {
    static let shared = StatusWindowController()
    func show(message: String) {}
}
final class VirtualDisplayManager {
    static var available = true
    static let instance = VirtualDisplayManager()
    static func shared() -> VirtualDisplayManager { instance }
    static func notchMenuBarAvailable() -> Bool { available }
    var notchFailure: String?, notchDisplayInUse = false
}
final class Setup: NSObject {
    let kEnableNotchMenuBarKey = "notch"
    var isActive = false, isSettingUp = false, isRestarting = false, currentVirtualID: UInt32 = 0
    var stream = false, ownMode = false, restarts = 0, saves = 0
    func streamWanted() -> Bool { stream }
    func panelOwnModeStatus() -> String? { ownMode ? "Panel mode" : nil }
    func saveCurrentDisplayArrangement() { if !isSettingUp && !isRestarting { saves += 1 } }
    func relaunchApp() { restarts += 1 }
    func rebuildMenu() {}
    var virtualDisplayConfig: PresetConfig?, unreadableModeID: UInt32 = 0
    var virtualModeFixTimes: [Date] = [], virtualModeRecheckPending = false
    func anotherAppHoldsADisplay() -> Bool { captured }
SWIFT
sed -En '/^    (@objc )?func (notchMenuBarWanted|notchMenuBarItems|toggleNotchMenuBar|logNotchDisplay|ensureVirtualDisplayMode|lookAtVirtualModeAgain)\(/,/^    }/ {
    s/CG(DisplayCopy|BeginDisplay|ConfigureDisplay|CompleteDisplay)/Test\1/g; s/\[CGDisplayMode\]/[TestDisplayMode]/
    s/^    func ensure/    @discardableResult&/; p; }' Sources/HiDPIDisplayApp.swift
echo '}'
sed -n '/^struct PresetConfig {/,/^}/p' Sources/HiDPIDisplayApp.swift
sed -n '/^func isOurVirtualDisplay(/,/^}/p' Sources/HiDPIDisplayApp.swift
cat <<'SWIFT'
var failures = 0, checks = 0
func check(_ ok: Bool, _ what: String) {
    checks += 1
    if !ok { failures += 1; print("FAIL \(what)") }
}

// 1. The same displays and the same answer as in Objective-C.
var others = 0
for v: UInt32 in [0, 0x0610, 0x1234, 0x4C2D, 0x756E6B6E, 0xFFFFFFFF] {
    for m: UInt32 in [0, 0x0F92, 0x0F93, 0x5678, 0x7476, 0xFFFFFFFF] {
        for s: UInt32 in [0, 0x4731, 0x4870, 0x4871, 0x4872, 0xFFFFFFFF] {
            for b: Int32 in [0, 1] {
                (vendor, model, serial, builtin) = (v, m, s, b)
                if isOurVirtualDisplay(1) != (v == 0x1234) { others += 1 }
                if v == 0x0610 && m == 0x0F93 && s == 0x4871 && b == 0 { check(isOurVirtualDisplay(1), "Swift: the notch display is ours") }
            }
        }
    }
}
check(others == 1, "Swift: \(others) displays with another answer than in 1.3.0, expected 1")

// 3. The option in the app: (state, option on, stream option on) -> next display is a notch
// display, the row can be clicked, there is a line below the row, a click restarts the app.
let cases: [(String, Bool, Bool, Bool, Bool, Bool, Bool)] = [
    ("no preset", false, false, false, true, false, false),
    ("no preset", true, false, true, true, false, false),
    ("no preset", true, true, false, false, true, false),
    ("preset", false, false, false, true, false, true),
    ("preset", true, false, true, true, false, true),
    ("preset", false, true, false, false, true, false),
    ("preset", true, true, false, false, true, false),
    ("notch display failed", true, false, true, true, true, true),
    ("mode of the monitor", false, false, false, true, false, false),
    ("mode of the monitor", true, false, true, true, true, false),
    ("setup", false, false, false, true, false, true),
    ("setup", true, false, true, true, false, true),
]
for (state, option, stream, wanted, clickable, line, restart) in cases {
    let app = Setup()
    UserDefaults.option = option
    app.stream = stream
    app.isActive = state == "preset" || state == "notch display failed"
    app.currentVirtualID = app.isActive ? 7 : 0
    app.ownMode = state == "mode of the monitor"
    app.isSettingUp = state == "setup"
    VirtualDisplayManager.instance.notchFailure = state == "notch display failed" ? "test" : nil
    let name = "\(state), option \(option ? "on" : "off"), stream \(stream ? "on" : "off")"
    check(app.notchMenuBarWanted() == wanted, "\(name): the next display is \(wanted ? "not " : "")a notch display")
    let items = app.notchMenuBarItems()
    check(items.count == (line ? 2 : 1) && (items[0].action != nil) == clickable && (items[0].state == .on) == option,
          "\(name): \(items.map { "\($0.title), clickable \($0.action != nil), state \($0.state.rawValue)" })")
    guard clickable else { continue }
    app.toggleNotchMenuBar(items[0])
    check(UserDefaults.option != option && app.restarts == (restart ? 1 : 0) && app.isRestarting == restart
          && app.saves == (app.isActive ? 1 : 0), "\(name): a click gives \(app.restarts) restarts and \(app.saves) saves")
}
VirtualDisplayManager.available = false
check(Setup().notchMenuBarItems().isEmpty, "no private classes: the row is there")

// 4. The mode that the app reads for its own display, and what the log says about it.
let app = Setup()
app.virtualDisplayConfig = PresetConfig(name: "test", width: 10240, height: 2880, logicalWidth: 5120, logicalHeight: 1440, ppi: 140, hiDPI: true)
(vendor, model, serial, builtin) = (0x0610, 0x0F93, 0x4871, 0)
func lines(_ code: () -> Void) -> String { logged = []; code(); return logged.joined(separator: "\n") }
for id: UInt32 in [7, 8] {
    app.currentVirtualID = id
    let first = lines { app.ensureVirtualDisplayMode() }, second = lines { app.ensureVirtualDisplayMode() }
    check(first.contains("virtual display \(id): mode not readable") && second.isEmpty, "no mode, display \(id): the log says '\(first)', then '\(second)'")
}
NSScreen.screens = [NSScreen(deviceDescription: [NSDeviceDescriptionKey("NSScreenNumber"): UInt32(8)], safeAreaInsets: NSEdgeInsets(top: 48.5, left: 0, bottom: 0, right: 0))]
check(lines(app.logNotchDisplay).isEmpty, "the normal display: the log has a line about the notch display")
VirtualDisplayManager.instance.notchDisplayInUse = true
let noMode = lines(app.logNotchDisplay)
check(noMode.contains("Notch display 8: IDs 0610 0F93 4871, built-in 0, known as ours: yes, mode not readable, space for the notch: 48.5 points"), "no mode: the log says '\(noMode)'")
currentMode = TestDisplayMode(width: 800, height: 600, pixelWidth: 1600, pixelHeight: 1200)
let fix = lines { app.ensureVirtualDisplayMode() }
check(fix.contains("was at 800x600 on 1600x1200 pixels, set to 5120x1440: ok") && currentMode?.pixelWidth == 10240, "800x600: the log says '\(fix)', the mode is \(currentMode!)")
currentMode = TestDisplayMode(width: 5120, height: 1440, pixelWidth: 10240, pixelHeight: 2880)
let right = lines { app.ensureVirtualDisplayMode(); app.logNotchDisplay() }
check(right.contains("yes, mode 5120x1440 on 10240x2880 pixels, space") && logged.count == 1, "the mode of the preset: the log says '\(right)'")

// 5. Another app sets a small mode while an app in full screen holds a display. macOS refuses the
// correction then. The app looks again, without an attempt as long as that app runs.
app.virtualModeFixTimes = []
currentMode = TestDisplayMode(width: 800, height: 600, pixelWidth: 1600, pixelHeight: 1200)
(DispatchQueue.waits, captured) = (true, true)
let refused = lines { app.ensureVirtualDisplayMode() }
check(refused.contains("set to 5120x1440: failed (1004)") && DispatchQueue.pending.count == 1, "refused: the log says '\(refused)', \(DispatchQueue.pending.count) looks wait")
for look in 1...3 {
    app.virtualModeFixTimes = []   // an attempt would be possible
    let text = lines { if !DispatchQueue.pending.isEmpty { DispatchQueue.pending.removeFirst()() } }
    check(text.isEmpty && DispatchQueue.pending.count == 1 && currentMode?.width == 800, "refused, look \(look): the log says '\(text)', \(DispatchQueue.pending.count) looks wait")
}
captured = false
app.virtualModeFixTimes = []   // the first attempt was more than a minute ago
let after = lines { if !DispatchQueue.pending.isEmpty { DispatchQueue.pending.removeFirst()() } }
check(after.contains("set to 5120x1440: ok") && currentMode?.width == 5120 && DispatchQueue.pending.isEmpty, "after that app: the log says '\(after)', the mode is \(currentMode!)")

// The end of that app is a display change now. The refused attempts just before it are no reason to wait.
currentMode = TestDisplayMode(width: 800, height: 600, pixelWidth: 1600, pixelHeight: 1200)
(app.virtualModeFixTimes, captured) = ([], true)
for _ in 1...6 { app.ensureVirtualDisplayMode() }
captured = false
let atOnce = lines { app.ensureVirtualDisplayMode() }
check(atOnce.contains("set to 5120x1440: ok") && currentMode?.width == 5120, "at the end of that app: the log says '\(atOnce)', the mode is \(currentMode!)")
check(app.virtualModeFixTimes.count == 1, "\(app.virtualModeFixTimes.count) attempts count")

print("\(failures) failures in \(checks) checks of the rule, the option and the mode in the app")
exit(failures == 0 ? 0 : 1)
SWIFT
} | swift -
