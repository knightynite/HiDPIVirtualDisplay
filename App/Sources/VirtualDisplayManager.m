// VirtualDisplayManager.m
// Implementation of virtual display creation using private CoreGraphics APIs
// Compiled with -fno-objc-arc - uses manual retain/release

#import "VirtualDisplayManager.h"
#import "CGVirtualDisplayPrivate.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <IOKit/IOKitLib.h>
#import <dlfcn.h>

// Compatibility for older SDKs
#ifndef kIOMainPortDefault
#define kIOMainPortDefault 0
#endif

// SkyLight's own classes for virtual displays, for the notch menu bar option.
// They are private: the code finds them by name at run time and looks for every
// method and its types before it uses the first one, see VDMNotchMissingPart().
struct SLVSizeFloat { float width; float height; };
struct SLVSizeInt { uint32_t width; uint32_t height; };
struct SLVPointFloat { float x; float y; };
struct SLVChromaticities {
    struct SLVPointFloat red;
    struct SLVPointFloat green;
    struct SLVPointFloat blue;
    struct SLVPointFloat white;
};

@interface SLVirtualDisplayConfiguration : NSObject
@property (nonatomic) uint64_t subtype;
- (instancetype)initWithName:(NSString *)name
                    vendorID:(uint64_t)vendorID
                   productID:(uint64_t)productID
                serialNumber:(uint64_t)serialNumber
           sizeInMillimeters:(struct SLVSizeFloat)sizeInMillimeters
         maximumSizeInPixels:(struct SLVSizeInt)maximumSizeInPixels
              chromaticities:(struct SLVChromaticities)chromaticities
                       error:(NSError **)error;
@end

@interface SLVirtualDisplayMode : NSObject
- (instancetype)initWithSizeInPixels:(struct SLVSizeInt)pixels
                        sizeInPoints:(struct SLVSizeInt)points
                         refreshRate:(float)rate
                               error:(NSError **)error;
@end

@interface SLVirtualDisplaySettings : NSObject
- (instancetype)initWithNativeMode:(SLVirtualDisplayMode *)nativeMode
                     preferredMode:(SLVirtualDisplayMode *)preferredMode
                     optionalModes:(NSArray<SLVirtualDisplayMode *> *)optionalModes
                         rotations:(uint64_t)rotations
                             error:(NSError **)error;
@end

@interface SLVirtualDisplay : NSObject
@property (readonly, nonatomic) uint32_t displayID;
- (instancetype)initWithConfiguration:(SLVirtualDisplayConfiguration *)config error:(NSError **)error;
- (BOOL)applySettings:(SLVirtualDisplaySettings *)settings error:(NSError **)error;
- (void)destroy;
@end

// Global array to retain windows that appear during display operations
// This prevents the CGVirtualDisplay framework's internal windows from being over-released
static NSMutableArray *_retainedWindows = nil;
static id _windowObserver = nil;

@interface VirtualDisplayManager () {
    CGVirtualDisplay *_display;
    CGVirtualDisplayDescriptor *_descriptor;
    CGVirtualDisplaySettings *_settings;
    CGVirtualDisplayMode *_mode;
    NSArray *_modesArray;
    NSString *_displayName;
    CGDirectDisplayID _currentDisplayID;
    // The notch display, and the objects that it was made from. Nil while the
    // normal display above is in use. The two never exist together.
    SLVirtualDisplay *_notchDisplay;
    NSArray *_notchParts;
    NSString *_notchFailure;
}
@end

// Defined in the HDR section below; also used for VRR mode detection.
static void *VDMSkyLightHandle(void);

/// Read a 16-bit fixed-point chromaticity value from a nested CF dictionary.
/// DisplayAttributes stores chromaticity as integers in [0, 65536] range.
static CGFloat cfDictGetFixed16(CFDictionaryRef dict, CFStringRef key) {
    CFNumberRef ref = CFDictionaryGetValue(dict, key);
    if (!ref) return 0;
    int32_t raw = 0;
    CFNumberGetValue(ref, kCFNumberSInt32Type, &raw);
    return (CGFloat)raw / 65536.0;
}

// The identity of the notch display. macOS makes the notch only with the vendor
// and product of an Apple panel: with 0x1234 and 0x5678 the same display had a
// normal menu bar (measured on a 57" G9, macOS 27). The serial number is ours.
// It is a fixed one for the ColorSync reason given at the normal display.
static const uint32_t kVDMNotchVendor = 0x0610;
static const uint32_t kVDMNotchProduct = 0x0F93;
static const uint32_t kVDMNotchSerial = 0x4871;

/// True for a virtual display that this app made, by the IDs that macOS reports.
/// All four values of the notch display must match, so that a real Apple display
/// does not pass. isOurVirtualDisplay() in HiDPIDisplayApp.swift is the same
/// rule, and App/Tests/notch-menu-bar.sh runs both on one table.
static BOOL VDMIsOurVirtualDisplay(CGDirectDisplayID displayID) {
    uint32_t vendor = CGDisplayVendorNumber(displayID);
    if (vendor == 0x1234) return YES;
    return vendor == kVDMNotchVendor && CGDisplayModelNumber(displayID) == kVDMNotchProduct &&
           CGDisplaySerialNumber(displayID) == kVDMNotchSerial && !CGDisplayIsBuiltin(displayID);
}

/// What the notch display needs and this macOS does not have: macOS 15, or a private
/// class or method, with the types of the declarations above. Nil when all is there.
static NSString *VDMNotchMissingPart(void) {
    // The author of the option (#16) used it on macOS 15. Nobody has tried it on an
    // older version, where a method with the same name could take other arguments.
    if (@available(macOS 15.0, *)) {
        VDMSkyLightHandle();
    } else {
        return @"the option needs macOS 15";
    }
    // A call with other types than in the declarations above can crash, and @try does
    // not catch that. The app would then crash again after each start. The types are in
    // the notation of the runtime, without the names of structs and the offsets.
    const struct { const char *name; SEL method; const char *types; } needed[] = {
        { "SLVirtualDisplayConfiguration", @selector(initWithName:vendorID:productID:serialNumber:sizeInMillimeters:maximumSizeInPixels:chromaticities:error:),
          "@@:@QQQ{ff}{II}{{ff}{ff}{ff}{ff}}^@" },
        { "SLVirtualDisplayConfiguration", @selector(setSubtype:), "v@:Q" },
        { "SLVirtualDisplayMode", @selector(initWithSizeInPixels:sizeInPoints:refreshRate:error:), "@@:{II}{II}f^@" },
        { "SLVirtualDisplaySettings", @selector(initWithNativeMode:preferredMode:optionalModes:rotations:error:), "@@:@@@Q^@" },
        { "SLVirtualDisplay", @selector(initWithConfiguration:error:), "@@:@^@" },
        { "SLVirtualDisplay", @selector(applySettings:error:), OBJC_BOOL_IS_BOOL ? "B@:@^@" : "c@:@^@" },  // arm64 : x86_64
        { "SLVirtualDisplay", @selector(displayID), "I@:" },
        { "SLVirtualDisplay", @selector(destroy), "v@:" },
    };
    for (size_t i = 0; i < sizeof(needed) / sizeof(needed[0]); i++) {
        // A class that is not there is Nil, and Nil answers NO.
        Class cls = NSClassFromString(@(needed[i].name));
        if (![cls instancesRespondToSelector:needed[i].method]) {
            return [NSString stringWithFormat:@"this macOS has no -[%s %@]",
                    needed[i].name, NSStringFromSelector(needed[i].method)];
        }
        const char *encoding = method_getTypeEncoding(class_getInstanceMethod(cls, needed[i].method));
        NSMutableString *types = [NSMutableString stringWithUTF8String:encoding ?: ""];
        [types replaceOccurrencesOfString:@"(?<=\\{)[^{=}]*=|[0-9]+" withString:@""
                                  options:NSRegularExpressionSearch range:NSMakeRange(0, types.length)];
        // Signed and unsigned are the lower and upper case of one letter, and the same for a call.
        if (strcasecmp(types.UTF8String ?: "", needed[i].types) != 0) {
            return [NSString stringWithFormat:@"this macOS has other types for -[%s %@]: %s",
                    needed[i].name, NSStringFromSelector(needed[i].method), encoding];
        }
    }
    return nil;
}

/// A mode of the notch display. Nil, with the reason in `error`, when SkyLight refuses it.
static SLVirtualDisplayMode *VDMNotchMode(struct SLVSizeInt pixels, struct SLVSizeInt points,
                                          double refreshRate, NSError **error) {
    SLVirtualDisplayMode *mode = [NSClassFromString(@"SLVirtualDisplayMode") alloc];
    return [[mode initWithSizeInPixels:pixels sizeInPoints:points refreshRate:(float)refreshRate error:error] autorelease];
}

@implementation VirtualDisplayManager

// Helper function to retain a window if not already retained
static void retainWindowIfNeeded(NSWindow *window) {
    if (window && ![_retainedWindows containsObject:window]) {
        [window retain];
        [_retainedWindows addObject:window];
        NSLog(@"VDM: Retained window: %p (class: %@, title: %@)",
              window, [window class], [window title] ?: @"<untitled>");
    }
}

+ (void)initialize {
    if (self == [VirtualDisplayManager class]) {
        // Initialize the retained windows array
        _retainedWindows = [[NSMutableArray alloc] init];
        [_retainedWindows retain];
        NSLog(@"VDM: Window retention array initialized");

        // Observe multiple window notifications to catch framework-created windows
        NSArray *notifications = @[
            NSWindowDidBecomeMainNotification,
            NSWindowDidBecomeKeyNotification,
            NSWindowDidUpdateNotification,
            NSWindowDidChangeScreenNotification,
            NSWindowDidExposeNotification
        ];

        for (NSNotificationName notifName in notifications) {
            [[NSNotificationCenter defaultCenter]
                addObserverForName:notifName
                object:nil
                queue:nil
                usingBlock:^(NSNotification *notification) {
                    retainWindowIfNeeded(notification.object);
                }];
        }

        // Also prevent windows from being released when they close
        [[NSNotificationCenter defaultCenter]
            addObserverForName:NSWindowWillCloseNotification
            object:nil
            queue:nil
            usingBlock:^(NSNotification *notification) {
                NSWindow *window = notification.object;
                if (window) {
                    // Extra retain to counteract the close release
                    [window retain];
                    NSLog(@"VDM: Extra retain on closing window: %p", window);
                }
            }];

        NSLog(@"VDM: Window observers installed");
    }
}

+ (instancetype)sharedManager {
    static VirtualDisplayManager *sharedManager = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedManager = [[VirtualDisplayManager alloc] init];
        [sharedManager retain];
        NSLog(@"VDM: Shared manager created");
    });
    return sharedManager;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _display = nil;
        _descriptor = nil;
        _settings = nil;
        _mode = nil;
        _modesArray = nil;
        _displayName = nil;
        _currentDisplayID = kCGNullDirectDisplay;

        // Retain all existing windows to prevent crash from framework window over-release
        for (NSWindow *window in [NSApp windows]) {
            retainWindowIfNeeded(window);
        }

        // Scan for windows once at init. The notification observers above will
        // catch any new windows going forward. The previous 2-second repeating
        // timer added unnecessary main-thread load during display operations.

        NSLog(@"VDM: Manager initialized");
    }
    return self;
}

- (CGDirectDisplayID)currentDisplayID {
    return _currentDisplayID;
}

+ (BOOL)notchMenuBarAvailable {
    return VDMNotchMissingPart() == nil;
}

- (BOOL)notchDisplayInUse {
    return _notchDisplay != nil;
}

- (NSString *)notchFailure {
    return _notchFailure;
}

/// A step of the notch display did not work. Remove what there is of it and keep
/// the reason for the log of the app.
- (CGDirectDisplayID)_notchDisplayFailed:(NSString *)step error:(NSError *)error {
    [_notchFailure release];
    _notchFailure = [(error ? [NSString stringWithFormat:@"%@: %@", step, error] : step) copy];
    NSLog(@"VDM: No notch display (%@)", _notchFailure);
    [self releaseDisplayObjects];
    return kCGNullDirectDisplay;
}

/// The virtual display of the notch menu bar option (#16). Display subtype 1665
/// and the IDs of an Apple panel make macOS treat it as a MacBook screen with a
/// notch, and such a screen has the tall menu bar.
/// Returns kCGNullDirectDisplay when a step fails. `notchFailure` then has the
/// reason, and the caller makes the normal display.
- (CGDirectDisplayID)_createNotchDisplayWithWidth:(unsigned int)width
                                           height:(unsigned int)height
                                              ppi:(unsigned int)ppi
                                            hiDPI:(BOOL)hiDPI
                                             name:(NSString *)name
                                      refreshRate:(double)refreshRate
                                       whitePoint:(CGPoint)whitePoint
                                       redPrimary:(CGPoint)redPrimary
                                     greenPrimary:(CGPoint)greenPrimary
                                      bluePrimary:(CGPoint)bluePrimary {
    [self releaseDisplayObjects];
    NSString *missing = VDMNotchMissingPart();
    if (missing) return [self _notchDisplayFailed:missing error:nil];

    @try {
        struct SLVSizeInt pixels = { width, height };
        struct SLVSizeInt points = { hiDPI ? width / 2 : width, hiDPI ? height / 2 : height };

        // The size of the desktop in points at the PPI of the preset, so a HiDPI
        // preset has twice its PPI here. SkyLight marks a display as HiDPI only
        // above 160 pixels per inch (read from its code). The real size of the
        // panel is no base for this: it gives less than 160 for some presets, and
        // while the panel mirrors, macOS reports another size for it.
        struct SLVSizeFloat size = {
            (float)points.width / (float)ppi * 25.4f,
            (float)points.height / (float)ppi * 25.4f
        };
        struct SLVChromaticities chromaticities = {
            { (float)redPrimary.x, (float)redPrimary.y },
            { (float)greenPrimary.x, (float)greenPrimary.y },
            { (float)bluePrimary.x, (float)bluePrimary.y },
            { (float)whitePoint.x, (float)whitePoint.y }
        };

        NSError *error = nil;
        SLVirtualDisplayConfiguration *config = [NSClassFromString(@"SLVirtualDisplayConfiguration") alloc];
        config = [[config initWithName:name
                              vendorID:kVDMNotchVendor
                             productID:kVDMNotchProduct
                          serialNumber:kVDMNotchSerial
                     sizeInMillimeters:size
                   maximumSizeInPixels:pixels
                        chromaticities:chromaticities
                                 error:&error] autorelease];
        if (!config) return [self _notchDisplayFailed:@"configuration" error:error];
        config.subtype = 1665;

        // Two modes on the same pixels: one point per pixel, and the HiDPI mode of
        // the preset, which is the preferred one.
        SLVirtualDisplayMode *nativeMode = VDMNotchMode(pixels, pixels, refreshRate, &error);
        if (!nativeMode) return [self _notchDisplayFailed:@"native mode" error:error];
        SLVirtualDisplayMode *preferredMode = nativeMode;
        NSArray *modes = @[nativeMode];
        if (hiDPI) {
            preferredMode = VDMNotchMode(pixels, points, refreshRate, &error);
            if (!preferredMode) return [self _notchDisplayFailed:@"HiDPI mode" error:error];
            modes = @[nativeMode, preferredMode];
        }

        SLVirtualDisplaySettings *settings = [NSClassFromString(@"SLVirtualDisplaySettings") alloc];
        settings = [[settings initWithNativeMode:nativeMode
                                   preferredMode:preferredMode
                                   optionalModes:modes
                                       rotations:1
                                           error:&error] autorelease];
        if (!settings) return [self _notchDisplayFailed:@"settings" error:error];

        // Kept as long as the display, like the objects of the normal one.
        _notchParts = [@[config, modes, settings] retain];

        // This fails while an earlier display with the same IDs still exists.
        // macOS can remove a display late when the screens sleep.
        SLVirtualDisplay *display = [NSClassFromString(@"SLVirtualDisplay") alloc];
        _notchDisplay = [display initWithConfiguration:config error:&error];
        if (!_notchDisplay) return [self _notchDisplayFailed:@"display" error:error];
        if (![_notchDisplay applySettings:settings error:&error]) {
            return [self _notchDisplayFailed:@"display settings" error:error];
        }
        CGDirectDisplayID displayID = _notchDisplay.displayID;
        if (displayID == kCGNullDirectDisplay) return [self _notchDisplayFailed:@"no display ID" error:nil];

        _currentDisplayID = displayID;
        NSLog(@"VDM: Notch display %u: %ux%u points on %ux%u pixels @ %.1f Hz, %.0fx%.0f mm",
              displayID, points.width, points.height, width, height, refreshRate, size.width, size.height);
        return displayID;

    } @catch (NSException *exception) {
        return [self _notchDisplayFailed:[NSString stringWithFormat:@"exception %@", exception] error:nil];
    }
}

// Internal creation method that accepts explicit color primaries.
// Both public create methods delegate to this.
- (CGDirectDisplayID)_createDisplayInternalWithWidth:(unsigned int)width
                                              height:(unsigned int)height
                                                 ppi:(unsigned int)ppi
                                               hiDPI:(BOOL)hiDPI
                                                name:(NSString *)name
                                         refreshRate:(double)refreshRate
                                          whitePoint:(CGPoint)whitePoint
                                          redPrimary:(CGPoint)redPrimary
                                        greenPrimary:(CGPoint)greenPrimary
                                         bluePrimary:(CGPoint)bluePrimary {

    NSLog(@"VDM: ========== CREATE START ==========");
    NSLog(@"VDM: %ux%u @ %u PPI, HiDPI=%@", width, height, ppi, hiDPI ? @"YES" : @"NO");
    NSLog(@"VDM: Primaries: R(%.4f,%.4f) G(%.4f,%.4f) B(%.4f,%.4f) W(%.4f,%.4f)",
          redPrimary.x, redPrimary.y, greenPrimary.x, greenPrimary.y,
          bluePrimary.x, bluePrimary.y, whitePoint.x, whitePoint.y);

    // Clear any leftovers from a previous create so overwriting the ivars
    // below can't leak partially-created objects.
    [self releaseDisplayObjects];

    @try {
        // alloc/init already returns an owned (+1) reference; the extra
        // retains this code used to add meant releaseDisplayObjects never
        // dropped the refcount to zero, so the CGVirtualDisplay never
        // deallocated and the virtual display survived every in-process
        // "destroy" (the phantom-display source).
        CGVirtualDisplaySettings *settings = [[CGVirtualDisplaySettings alloc] init];
        settings.hiDPI = hiDPI ? 1 : 0;
        _settings = settings;

        CGVirtualDisplayDescriptor *descriptor = [[CGVirtualDisplayDescriptor alloc] init];
        // Use a dedicated serial queue instead of the main queue.
        // Main queue contention between virtual display callbacks and UI/timer
        // work contributed to the WindowServer deadlock.
        dispatch_queue_t eventQueue = dispatch_queue_create("com.hidpi.virtualdisplay.events",
                                                            DISPATCH_QUEUE_SERIAL);
        descriptor.queue = eventQueue;  // property retains it
        dispatch_release(eventQueue);

        _displayName = [name copy];
        descriptor.name = _displayName;

        // Set color primaries — when these match the physical display's EDID,
        // ColorSync can use an identity transform (no per-frame color conversion).
        descriptor.whitePoint = whitePoint;
        descriptor.redPrimary = redPrimary;
        descriptor.greenPrimary = greenPrimary;
        descriptor.bluePrimary = bluePrimary;

        float widthInInches = (float)width / (float)ppi;
        float heightInInches = (float)height / (float)ppi;
        descriptor.sizeInMillimeters = CGSizeMake(widthInInches * 25.4f, heightInInches * 25.4f);

        descriptor.maxPixelsWide = width;
        descriptor.maxPixelsHigh = height;
        descriptor.vendorID = 0x1234;
        descriptor.productID = 0x5678;
        // Use a fixed serial so ColorSync can reuse the same ICC profile
        // across restarts. arc4random() was generating a new serial every time,
        // causing ColorSync to create thousands of unique ICC profiles (4000+)
        // which made colorsync.displayservices spin at 60%+ CPU.
        descriptor.serialNum = 0x4731;
        descriptor.terminationHandler = nil;

        _descriptor = descriptor;

        unsigned int modeWidth = hiDPI ? width / 2 : width;
        unsigned int modeHeight = hiDPI ? height / 2 : height;
        NSLog(@"VDM: Mode: %ux%u", modeWidth, modeHeight);

        CGVirtualDisplayMode *mode = [[CGVirtualDisplayMode alloc] initWithWidth:modeWidth
                                                                          height:modeHeight
                                                                     refreshRate:refreshRate];
        if (!mode) {
            NSLog(@"VDM: ERROR - Failed to create mode");
            [self releaseDisplayObjects];
            return kCGNullDirectDisplay;
        }
        _mode = mode;

        // Single-mode array — adding a 60 Hz fallback caused macOS to silently
        // pick the fallback over the requested rate after some mirror configs,
        // making the virtual render at 60 Hz even when the user asked for 120
        // (the panel scanned at 120 but content only updated 60 times/sec).
        // The caller is now responsible for clamping the requested rate to a
        // value the panel actually supports (via maxSupportedRefreshRate).
        NSMutableArray *modes = [NSMutableArray arrayWithObject:_mode];
        _modesArray = [modes retain];
        _settings.modes = _modesArray;

        NSLog(@"VDM: Creating display...");
        CGVirtualDisplay *display = [[CGVirtualDisplay alloc] initWithDescriptor:_descriptor];
        if (!display) {
            NSLog(@"VDM: ERROR - Failed to create display");
            [self releaseDisplayObjects];
            return kCGNullDirectDisplay;
        }
        _display = display;
        NSLog(@"VDM: Display created: %p", _display);

        NSLog(@"VDM: Applying settings...");
        BOOL applied = [_display applySettings:_settings];
        if (!applied) {
            NSLog(@"VDM: ERROR - Failed to apply settings");
            [self releaseDisplayObjects];
            return kCGNullDirectDisplay;
        }
        NSLog(@"VDM: Settings applied");

        CGDirectDisplayID displayID = _display.displayID;
        _currentDisplayID = displayID;
        NSLog(@"VDM: Display ID: %u", displayID);

        if (displayID == 0 || displayID == kCGNullDirectDisplay) {
            NSLog(@"VDM: ERROR - Invalid display ID");
            [self releaseDisplayObjects];
            return kCGNullDirectDisplay;
        }

        NSLog(@"VDM: ========== CREATE COMPLETE ==========");
        return displayID;

    } @catch (NSException *exception) {
        NSLog(@"VDM: EXCEPTION: %@", exception);
        [self releaseDisplayObjects];
        return kCGNullDirectDisplay;
    }
}

- (CGDirectDisplayID)createVirtualDisplayWithWidth:(unsigned int)width
                                            height:(unsigned int)height
                                               ppi:(unsigned int)ppi
                                             hiDPI:(BOOL)hiDPI
                                              name:(NSString *)name
                                       refreshRate:(double)refreshRate {
    // Default to sRGB primaries when no target display is specified
    return [self _createDisplayInternalWithWidth:width height:height ppi:ppi
                                          hiDPI:hiDPI name:name refreshRate:refreshRate
                                     whitePoint:CGPointMake(0.3127, 0.3290)
                                     redPrimary:CGPointMake(0.6400, 0.3300)
                                   greenPrimary:CGPointMake(0.3000, 0.6000)
                                    bluePrimary:CGPointMake(0.1500, 0.0600)];
}

- (CGDirectDisplayID)createG9VirtualDisplayWithScaledWidth:(unsigned int)scaledWidth
                                              scaledHeight:(unsigned int)scaledHeight {
    // Detect refresh rate from the actual external display, not the built-in screen
    double refreshRate = 60.0;
    CGDirectDisplayID displayList[32];
    uint32_t displayCount;
    if (CGGetOnlineDisplayList(32, displayList, &displayCount) == kCGErrorSuccess) {
        for (uint32_t i = 0; i < displayCount; i++) {
            if (!CGDisplayIsBuiltin(displayList[i]) && !VDMIsOurVirtualDisplay(displayList[i])) {
                CGDisplayModeRef mode = CGDisplayCopyDisplayMode(displayList[i]);
                if (mode) {
                    double rate = CGDisplayModeGetRefreshRate(mode);
                    CGDisplayModeRelease(mode);
                    if (rate > 0) {
                        refreshRate = rate;
                        NSLog(@"VDM: Detected external monitor refresh rate: %.0f Hz", rate);
                        break;
                    }
                }
            }
        }
    }
    NSLog(@"VDM: G9 convenience method using refresh rate: %.1f Hz", refreshRate);

    return [self createVirtualDisplayWithWidth:scaledWidth * 2
                                        height:scaledHeight * 2
                                           ppi:140
                                         hiDPI:YES
                                          name:@"G9 HiDPI Virtual"
                                   refreshRate:refreshRate];
}

- (BOOL)mirrorDisplay:(CGDirectDisplayID)sourceDisplayID
            toDisplay:(CGDirectDisplayID)targetDisplayID {
    return [self mirrorDisplay:sourceDisplayID toDisplay:targetDisplayID atRate:0.0];
}

/// Copy the panel's desktop-usable mode list. Caller owns the result.
static CFArrayRef VDMCopyDesktopModes(CGDirectDisplayID displayID) {
    NSDictionary *opts = @{ (__bridge NSString *)kCGDisplayShowDuplicateLowResolutionModes: @YES };
    return CGDisplayCopyAllDisplayModes(displayID, (__bridge CFDictionaryRef)opts);
}

/// IOKit marks the timings the panel declares as its own. Not in the CoreGraphics
/// headers, but CGDisplayModeGetIOFlags returns the IOKit flag word verbatim.
static const uint32_t kVDMDisplayModeNativeFlag = 0x02000000;

/// Whether a mode maps one point to one pixel, i.e. a real scanout mode rather
/// than a HiDPI or scaled duplicate of a smaller one.
static BOOL VDMIsOneToOne(CGDisplayModeRef mode) {
    return CGDisplayModeGetWidth(mode) == CGDisplayModeGetPixelWidth(mode) &&
           CGDisplayModeGetHeight(mode) == CGDisplayModeGetPixelHeight(mode);
}

/// The panel's native pixel grid.
///
/// Prefers the timings IOKit flags as native, because "biggest mode in the list"
/// is not trustworthy here: while a mirror is attached, the target inherits the
/// source's mode, so a physical 7680x2160 panel mirroring a 5120x1440 HiDPI
/// virtual reports a 10240x2880 mode it cannot actually scan out. Falls back to
/// the largest one-to-one mode for panels that flag nothing.
/// Returns NO when the panel reports nothing usable.
/// Native pixel grid within an already-copied mode list. Callers that also walk
/// the list share this so both see one snapshot: the list can change under a
/// mode switch, and picking a native size out of one array while searching
/// another can leave the search with nothing to match.
static BOOL VDMNativePixelSizeInModes(CFArrayRef modes, size_t *outWidth, size_t *outHeight) {
    size_t flaggedW = 0, flaggedH = 0, flaggedPixels = 0;
    size_t oneToOneW = 0, oneToOneH = 0, oneToOnePixels = 0;

    CFIndex count = CFArrayGetCount(modes);
    for (CFIndex i = 0; i < count; i++) {
        CGDisplayModeRef mode = (CGDisplayModeRef)CFArrayGetValueAtIndex(modes, i);
        if (!CGDisplayModeIsUsableForDesktopGUI(mode)) continue;
        // Both candidates require one-to-one. The native flag travels with an
        // inherited mirror mode as readily as with a real one, so on its own it
        // is not enough to tell the panel's own timings from the source's.
        if (!VDMIsOneToOne(mode)) continue;

        size_t w = CGDisplayModeGetPixelWidth(mode);
        size_t h = CGDisplayModeGetPixelHeight(mode);

        if ((CGDisplayModeGetIOFlags(mode) & kVDMDisplayModeNativeFlag) && w * h > flaggedPixels) {
            flaggedPixels = w * h;
            flaggedW = w;
            flaggedH = h;
        }
        if (w * h > oneToOnePixels) {
            oneToOnePixels = w * h;
            oneToOneW = w;
            oneToOneH = h;
        }
    }

    size_t w = flaggedPixels ? flaggedW : oneToOneW;
    size_t h = flaggedPixels ? flaggedH : oneToOneH;
    if (w == 0 || h == 0) return NO;
    if (outWidth) *outWidth = w;
    if (outHeight) *outHeight = h;
    return YES;
}

BOOL VDMNativePixelSize(CGDirectDisplayID displayID, size_t *outWidth, size_t *outHeight) {
    CFArrayRef modes = VDMCopyDesktopModes(displayID);
    if (!modes) return NO;
    BOOL found = VDMNativePixelSizeInModes(modes, outWidth, outHeight);
    CFRelease(modes);
    return found;
}

// Deprecated since macOS 10.9 without a replacement. Resolved at runtime, so that
// the app still starts on a macOS that does not have it.
typedef boolean_t (*CGDisplayIsCapturedFn)(CGDirectDisplayID displayID);

BOOL VDMDisplayIsCaptured(CGDirectDisplayID displayID) {
    static CGDisplayIsCapturedFn fn = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fn = (CGDisplayIsCapturedFn)dlsym(RTLD_DEFAULT, "CGDisplayIsCaptured");
    });
    // For an ID that is not a display, the answer is -1 (measured on macOS 27.2).
    return fn != NULL && fn(displayID) == 1;
}

// SkyLight's per-mode VRR query. The mode number it takes is the CGS mode
// index, which CGDisplayModeGetIODisplayModeID returns on Apple Silicon.
// On Intel the two ID spaces may differ, but the function bounds-checks the
// index against the display's mode table (confirmed by disassembly) and
// returns false out of range — i.e. "fixed", the safe pre-fix behavior.
typedef bool (*SLSIsDisplayModeVRRFn)(int displayID, int modeNum);

BOOL VDMDisplayModeIsVRR(CGDirectDisplayID displayID, CGDisplayModeRef mode) {
    if (!mode) return NO;
    static SLSIsDisplayModeVRRFn fn = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fn = (SLSIsDisplayModeVRRFn)dlsym(VDMSkyLightHandle(), "SLSIsDisplayModeVRR");
        if (!fn) {
            NSLog(@"VDM: SLSIsDisplayModeVRR unavailable — treating all modes as fixed-rate");
        }
    });
    if (!fn) return NO;
    return fn((int)displayID, CGDisplayModeGetIODisplayModeID(mode)) ? YES : NO;
}

/// Pick the mode to pin the physical panel to before mirroring.
///
/// Resolution wins over refresh rate. Pinning below the native pixel grid to
/// hit a requested rate makes the monitor rescale everything the mirror sends
/// it, which costs far more detail than the extra frames are worth. Bandwidth
/// limited links hit this constantly: a panel that does native at 60 Hz but
/// only half-height at 120 Hz used to get pinned to the half-height mode.
///
/// Variable-refresh (Adaptive Sync) modes are never preferred. With Adaptive
/// Sync enabled in the monitor's OSD, macOS marks the panel's top-rate modes
/// as VRR, and they are indistinguishable from fixed modes by size and rate
/// alone — so the pin used to land on one, leaving the panel in variable
/// scanout while mirroring a fixed-rate virtual source. That combination
/// glitches the hardware cursor plane (the disappearing cursor of issue #7).
///
/// Order of preference:
///   1. native pixel grid at the requested rate, fixed-rate
///   2. native pixel grid at its own highest fixed rate
///   3. native pixel grid at the requested rate, VRR (only if native has no
///      fixed mode at all — keeps today's behavior rather than downscaling)
///   4. largest fixed mode at the requested rate (only if native size is unknown)
///
/// Returns NULL if nothing matches. Caller owns the returned mode and must
/// release it via CGDisplayModeRelease().
static CGDisplayModeRef CopyBestModeAtRate(CGDirectDisplayID displayID, double refreshRate) {
    CFArrayRef modes = VDMCopyDesktopModes(displayID);
    if (!modes) return NULL;

    size_t nativeW = 0, nativeH = 0;
    BOOL haveNative = VDMNativePixelSizeInModes(modes, &nativeW, &nativeH);

    CGDisplayModeRef nativeAtRate = NULL;    // native grid, requested rate, fixed
    CGDisplayModeRef nativeFastest = NULL;   // native grid, highest fixed rate
    CGDisplayModeRef nativeVRRAtRate = NULL; // native grid, requested rate, VRR
    CGDisplayModeRef anyAtRate = NULL;       // last resort: biggest fixed at requested rate
    double nativeFastestRate = -1;
    size_t anyAtRatePixels = 0;

    CFIndex count = CFArrayGetCount(modes);
    for (CFIndex i = 0; i < count; i++) {
        CGDisplayModeRef mode = (CGDisplayModeRef)CFArrayGetValueAtIndex(modes, i);
        if (!CGDisplayModeIsUsableForDesktopGUI(mode)) continue;
        // Only ever pin a one-to-one mode. Handing the panel a HiDPI duplicate
        // would put it in a scaled desktop mode, which is what we are trying to
        // avoid in the first place.
        if (!VDMIsOneToOne(mode)) continue;

        double rate = CGDisplayModeGetRefreshRate(mode);
        BOOL rateMatches = fabs(rate - refreshRate) <= 0.5;

        size_t pw = CGDisplayModeGetPixelWidth(mode);
        size_t ph = CGDisplayModeGetPixelHeight(mode);
        BOOL isNativeSize = haveNative && pw == nativeW && ph == nativeH;

        if (VDMDisplayModeIsVRR(displayID, mode)) {
            if (isNativeSize && rateMatches && !nativeVRRAtRate) nativeVRRAtRate = mode;
            continue;
        }

        if (isNativeSize) {
            if (rateMatches && !nativeAtRate) nativeAtRate = mode;
            // nativeFastestRate is seeded at -1, so a panel that reports 0 Hz
            // for its native timing still lands here rather than falling
            // through to a smaller mode.
            if (rate > nativeFastestRate) {
                nativeFastestRate = rate;
                nativeFastest = mode;
            }
        }

        if (rateMatches && pw * ph > anyAtRatePixels) {
            anyAtRatePixels = pw * ph;
            anyAtRate = mode;
        }
    }

    CGDisplayModeRef best = nativeAtRate;
    if (!best) best = nativeFastest;
    if (best && best != nativeAtRate) {
        NSLog(@"VDM: Panel %u has no fixed %.1f Hz mode at native %zux%zu — keeping native at %.1f Hz "
              @"instead of dropping resolution", displayID, refreshRate, nativeW, nativeH,
              CGDisplayModeGetRefreshRate(best));
    }
    if (!best && nativeVRRAtRate) {
        NSLog(@"VDM: WARN - Panel %u offers no fixed-rate mode at native %zux%zu, pinning the VRR "
              @"mode at %.1f Hz (cursor may glitch — consider disabling Adaptive Sync)",
              displayID, nativeW, nativeH, refreshRate);
        best = nativeVRRAtRate;
    }
    if (!best && anyAtRate) {
        NSLog(@"VDM: WARN - Panel %u offers no native-size mode, falling back to largest mode at %.1f Hz",
              displayID, refreshRate);
        best = anyAtRate;
    }

    CGDisplayModeRef retained = best ? (CGDisplayModeRef)CGDisplayModeRetain(best) : NULL;
    CFRelease(modes);
    return retained;
}

/// Whether the panel currently advertises any variable-refresh modes, i.e.
/// Adaptive Sync is enabled in the monitor's OSD. macOS handles mirroring onto
/// such a panel differently (see mirrorDisplay:toDisplay:atRate:).
static BOOL VDMDisplayHasVRRModes(CGDirectDisplayID displayID) {
    CFArrayRef modes = VDMCopyDesktopModes(displayID);
    if (!modes) return NO;
    BOOL found = NO;
    CFIndex count = CFArrayGetCount(modes);
    for (CFIndex i = 0; i < count && !found; i++) {
        CGDisplayModeRef mode = (CGDisplayModeRef)CFArrayGetValueAtIndex(modes, i);
        found = VDMDisplayModeIsVRR(displayID, mode);
    }
    CFRelease(modes);
    return found;
}

/// Put the target display back into `mode` after a failed mirror attempt so
/// the panel isn't stranded in the pinned mode the user never asked for.
/// Best-effort; no-op when mode is NULL or unchanged.
static void VDMRestorePinnedMode(CGDirectDisplayID displayID, CGDisplayModeRef mode) {
    if (!mode) return;
    CGDisplayModeRef current = CGDisplayCopyDisplayMode(displayID);
    BOOL unchanged = current &&
        CGDisplayModeGetWidth(current) == CGDisplayModeGetWidth(mode) &&
        CGDisplayModeGetHeight(current) == CGDisplayModeGetHeight(mode) &&
        fabs(CGDisplayModeGetRefreshRate(current) - CGDisplayModeGetRefreshRate(mode)) < 0.5;
    if (current) CGDisplayModeRelease(current);
    if (unchanged) return;

    CGDisplayConfigRef config;
    if (CGBeginDisplayConfiguration(&config) != kCGErrorSuccess) return;
    if (CGConfigureDisplayWithDisplayMode(config, displayID, mode, NULL) != kCGErrorSuccess) {
        CGCancelDisplayConfiguration(config);
        return;
    }
    CGError err = CGCompleteDisplayConfiguration(config, kCGConfigureForSession);
    NSLog(@"VDM: Restored target %u to original mode after failed mirror (err=%d)", displayID, err);
}

- (BOOL)mirrorDisplay:(CGDirectDisplayID)sourceDisplayID
            toDisplay:(CGDirectDisplayID)targetDisplayID
               atRate:(double)refreshRate {

    NSLog(@"VDM: Mirror %u -> %u (pin target to %.1f Hz)",
          sourceDisplayID, targetDisplayID, refreshRate);

    // Remember the target's mode so a failed mirror doesn't strand the
    // panel in the pinned mode with no HiDPI to show for it.
    CGDisplayModeRef originalMode = CGDisplayCopyDisplayMode(targetDisplayID);

    // Step 1 — pin the physical target to a fixed-rate native mode in its
    // OWN config block BEFORE the mirror is set up. Combining pin + mirror
    // in one config block conflicts (the mirror call resets target mode and
    // rejects the whole config). Doing it first ensures the panel is in a
    // stable fixed scanout when the mirror call attaches it to the source.
    //
    // NOTE: on Adaptive Sync panels the mirror call still replaces this mode
    // with a synthesized VRR mirror mode. That is repaired by a LATER re-pin
    // (reassertFixedModeOnDisplay:atRate:) that the caller issues once the
    // target has dropped out of the online display list — NOT here.
    // Re-pinning while the target is still online (immediately or on a
    // timer) aborts WindowServer's mirror transition halfway and leaves the
    // hardware cursor drawn at the wrong scale and position (verified on a
    // G95NC with Adaptive Sync on).
    if (refreshRate > 0) {
        CGDisplayModeRef pinMode = CopyBestModeAtRate(targetDisplayID, refreshRate);
        if (pinMode) {
            CGDisplayConfigRef pinConfig;
            if (CGBeginDisplayConfiguration(&pinConfig) == kCGErrorSuccess) {
                NSLog(@"VDM: Pinning target to %zux%zu @ %.1f Hz",
                      CGDisplayModeGetWidth(pinMode),
                      CGDisplayModeGetHeight(pinMode),
                      CGDisplayModeGetRefreshRate(pinMode));
                CGError pinErr = CGConfigureDisplayWithDisplayMode(pinConfig, targetDisplayID, pinMode, NULL);
                if (pinErr == kCGErrorSuccess) {
                    pinErr = CGCompleteDisplayConfiguration(pinConfig, kCGConfigureForSession);
                    if (pinErr != kCGErrorSuccess) {
                        NSLog(@"VDM: WARN - Pin complete failed: %d", pinErr);
                    }
                } else {
                    NSLog(@"VDM: WARN - Pin configure failed: %d", pinErr);
                    CGCancelDisplayConfiguration(pinConfig);
                }
            }
            CGDisplayModeRelease(pinMode);
        } else {
            NSLog(@"VDM: WARN - No %.1f Hz mode found on target %u",
                  refreshRate, targetDisplayID);
        }
    }

    // Step 2 — configure the mirror in its own config block.
    CGDisplayConfigRef configRef;
    CGError err = CGBeginDisplayConfiguration(&configRef);
    if (err != kCGErrorSuccess) {
        NSLog(@"VDM: ERROR - Begin config failed: %d", err);
        VDMRestorePinnedMode(targetDisplayID, originalMode);
        if (originalMode) CGDisplayModeRelease(originalMode);
        return NO;
    }

    err = CGConfigureDisplayMirrorOfDisplay(configRef, targetDisplayID, sourceDisplayID);
    if (err != kCGErrorSuccess) {
        NSLog(@"VDM: ERROR - Configure mirror failed: %d", err);
        CGCancelDisplayConfiguration(configRef);
        VDMRestorePinnedMode(targetDisplayID, originalMode);
        if (originalMode) CGDisplayModeRelease(originalMode);
        return NO;
    }

    // Use kCGConfigureForSession instead of kCGConfigurePermanently to avoid
    // triggering ColorSync profile persistence I/O that can stall the daemon.
    err = CGCompleteDisplayConfiguration(configRef, kCGConfigureForSession);
    if (err != kCGErrorSuccess) {
        NSLog(@"VDM: ERROR - Complete config failed: %d", err);
        VDMRestorePinnedMode(targetDisplayID, originalMode);
        if (originalMode) CGDisplayModeRelease(originalMode);
        return NO;
    }
    if (originalMode) CGDisplayModeRelease(originalMode);

    // Verify what the panel ended up at — this is the ground truth for
    // whether the pin survived. Log so we can confirm without needing to
    // perceive the difference visually.
    CGDisplayModeRef actual = CGDisplayCopyDisplayMode(targetDisplayID);
    if (actual) {
        NSLog(@"VDM: Mirror success — target %u now at %zux%zu @ %.1f Hz (%@, mode %d, online=%d)",
              targetDisplayID,
              CGDisplayModeGetWidth(actual),
              CGDisplayModeGetHeight(actual),
              CGDisplayModeGetRefreshRate(actual),
              VDMDisplayModeIsVRR(targetDisplayID, actual) ? @"VRR" : @"fixed",
              CGDisplayModeGetIODisplayModeID(actual),
              CGDisplayIsOnline(targetDisplayID));
        CGDisplayModeRelease(actual);
    } else {
        NSLog(@"VDM: Mirror success (could not read back target mode)");
    }
    return YES;
}

- (BOOL)displayHasAdaptiveSync:(CGDirectDisplayID)displayID {
    return VDMDisplayHasVRRModes(displayID);
}

- (BOOL)reassertFixedModeOnDisplay:(CGDirectDisplayID)displayID atRate:(double)refreshRate {
    CGDisplayModeRef pinMode = CopyBestModeAtRate(displayID, refreshRate);
    if (!pinMode) {
        NSLog(@"VDM: Re-pin: no fixed mode found on display %u at %.1f Hz", displayID, refreshRate);
        return NO;
    }

    CGDisplayModeRef current = CGDisplayCopyDisplayMode(displayID);
    BOOL alreadyPinned = current &&
        CGDisplayModeGetIODisplayModeID(current) == CGDisplayModeGetIODisplayModeID(pinMode);
    if (current) CGDisplayModeRelease(current);
    if (alreadyPinned) {
        // Steady-state no-op: the periodic backstop lands here every 30s
        // while the deep mirror is pinned, so don't log.
        CGDisplayModeRelease(pinMode);
        return YES;
    }

    // Enforce the contract from the header: re-pinning while the target is
    // still in the online list aborts the mirror transition halfway and
    // leaves the cursor drawn at the wrong scale and position.
    if (CGDisplayIsOnline(displayID)) {
        NSLog(@"VDM: Re-pin: display %u is still online (mirror not settled) — refusing", displayID);
        CGDisplayModeRelease(pinMode);
        return NO;
    }

    NSLog(@"VDM: Re-pin: setting display %u to fixed mode %d (%zux%zu @ %.1f Hz)",
          displayID, CGDisplayModeGetIODisplayModeID(pinMode),
          CGDisplayModeGetWidth(pinMode), CGDisplayModeGetHeight(pinMode),
          CGDisplayModeGetRefreshRate(pinMode));

    BOOL ok = NO;
    CGDisplayConfigRef config;
    if (CGBeginDisplayConfiguration(&config) == kCGErrorSuccess) {
        CGError e = CGConfigureDisplayWithDisplayMode(config, displayID, pinMode, NULL);
        if (e == kCGErrorSuccess) {
            e = CGCompleteDisplayConfiguration(config, kCGConfigureForSession);
            ok = (e == kCGErrorSuccess);
            if (!ok) NSLog(@"VDM: WARN - Re-pin complete failed: %d", e);
        } else {
            NSLog(@"VDM: WARN - Re-pin configure failed: %d", e);
            CGCancelDisplayConfiguration(config);
        }
    }
    CGDisplayModeRelease(pinMode);

    CGDisplayModeRef readback = CGDisplayCopyDisplayMode(displayID);
    if (readback) {
        NSLog(@"VDM: Re-pin result: display %u at %zux%zu @ %.1f Hz (%@, mode %d, online=%d)",
              displayID,
              CGDisplayModeGetWidth(readback), CGDisplayModeGetHeight(readback),
              CGDisplayModeGetRefreshRate(readback),
              VDMDisplayModeIsVRR(displayID, readback) ? @"VRR" : @"fixed",
              CGDisplayModeGetIODisplayModeID(readback),
              CGDisplayIsOnline(displayID));
        CGDisplayModeRelease(readback);
    }
    return ok;
}

/// Best fixed desktop mode of the panel with exactly this point and pixel size.
/// Prefers the requested rate, otherwise the fastest. Caller releases.
static CGDisplayModeRef VDMCopyPanelMode(CGDirectDisplayID displayID,
                                         size_t pointWidth, size_t pointHeight,
                                         size_t pixelWidth, size_t pixelHeight,
                                         double refreshRate) {
    CFArrayRef modes = VDMCopyDesktopModes(displayID);
    if (!modes) return NULL;

    CGDisplayModeRef atRate = NULL, fastest = NULL;
    double fastestRate = -1;
    CFIndex count = CFArrayGetCount(modes);
    for (CFIndex i = 0; i < count; i++) {
        CGDisplayModeRef mode = (CGDisplayModeRef)CFArrayGetValueAtIndex(modes, i);
        if (!CGDisplayModeIsUsableForDesktopGUI(mode)) continue;
        if (CGDisplayModeGetWidth(mode) != pointWidth || CGDisplayModeGetHeight(mode) != pointHeight) continue;
        if (CGDisplayModeGetPixelWidth(mode) != pixelWidth || CGDisplayModeGetPixelHeight(mode) != pixelHeight) continue;
        // Same rule as the mirror pin: a variable-rate mode breaks the hardware
        // cursor path and does not hold a steady rate.
        if (VDMDisplayModeIsVRR(displayID, mode)) continue;

        double rate = CGDisplayModeGetRefreshRate(mode);
        if (refreshRate > 0 && fabs(rate - refreshRate) <= 0.5 && !atRate) atRate = mode;
        if (rate > fastestRate) { fastestRate = rate; fastest = mode; }
    }

    CGDisplayModeRef best = atRate ? atRate : fastest;
    if (best) CGDisplayModeRetain(best);
    CFRelease(modes);
    return best;
}

- (BOOL)panel:(CGDirectDisplayID)displayID
    hasModeWithPointWidth:(size_t)pointWidth pointHeight:(size_t)pointHeight
               pixelWidth:(size_t)pixelWidth pixelHeight:(size_t)pixelHeight {
    CGDisplayModeRef mode = VDMCopyPanelMode(displayID, pointWidth, pointHeight, pixelWidth, pixelHeight, 0);
    if (!mode) return NO;
    CGDisplayModeRelease(mode);
    return YES;
}

- (BOOL)setPanelMode:(CGDirectDisplayID)displayID
          pointWidth:(size_t)pointWidth pointHeight:(size_t)pointHeight
          pixelWidth:(size_t)pixelWidth pixelHeight:(size_t)pixelHeight
              atRate:(double)refreshRate {
    CGDisplayModeRef mode = VDMCopyPanelMode(displayID, pointWidth, pointHeight, pixelWidth, pixelHeight, refreshRate);
    if (!mode) {
        NSLog(@"VDM: Panel %u has no fixed %zux%zu mode on %zux%zu pixels", displayID,
              pointWidth, pointHeight, pixelWidth, pixelHeight);
        return NO;
    }
    int32_t wanted = CGDisplayModeGetIODisplayModeID(mode);
    NSLog(@"VDM: Panel mode: setting display %u to mode %d (%zux%zu on %zux%zu pixels @ %.1f Hz)",
          displayID, wanted, pointWidth, pointHeight, pixelWidth, pixelHeight,
          CGDisplayModeGetRefreshRate(mode));

    CGDisplayConfigRef config;
    CGError e = CGBeginDisplayConfiguration(&config);
    if (e == kCGErrorSuccess) {
        e = CGConfigureDisplayWithDisplayMode(config, displayID, mode, NULL);
        if (e == kCGErrorSuccess) {
            // Permanent, unlike the mirror setup: nothing of ours stays running
            // to hold this mode, so macOS has to remember it for the panel the
            // way it does for a choice made in System Settings.
            e = CGCompleteDisplayConfiguration(config, kCGConfigurePermanently);
        } else {
            CGCancelDisplayConfiguration(config);
        }
    }
    CGDisplayModeRelease(mode);
    if (e != kCGErrorSuccess) {
        NSLog(@"VDM: WARN - Panel mode switch failed: %d", e);
        return NO;
    }

    CGDisplayModeRef readback = CGDisplayCopyDisplayMode(displayID);
    BOOL ok = readback && CGDisplayModeGetIODisplayModeID(readback) == wanted;
    if (readback) CGDisplayModeRelease(readback);
    if (!ok) NSLog(@"VDM: WARN - Panel mode switch reported success but the panel is in another mode");
    return ok;
}

- (BOOL)stopMirroringForDisplay:(CGDirectDisplayID)displayID {
    NSLog(@"VDM: Stop mirror for %u", displayID);

    CGDisplayConfigRef configRef;
    CGError err = CGBeginDisplayConfiguration(&configRef);
    if (err != kCGErrorSuccess) return NO;

    err = CGConfigureDisplayMirrorOfDisplay(configRef, displayID, kCGNullDirectDisplay);
    if (err != kCGErrorSuccess) {
        CGCancelDisplayConfiguration(configRef);
        return NO;
    }

    err = CGCompleteDisplayConfiguration(configRef, kCGConfigureForSession);
    if (err != kCGErrorSuccess) return NO;

    NSLog(@"VDM: Stop mirror success");
    return YES;
}

- (void)destroyVirtualDisplay:(CGDirectDisplayID)displayID {
    NSLog(@"VDM: destroyVirtualDisplay called for %u", displayID);
    if (displayID == _currentDisplayID) {
        [self releaseDisplayObjects];
    }
}

- (void)destroyAllVirtualDisplays {
    NSLog(@"VDM: destroyAllVirtualDisplays called");
    [self releaseDisplayObjects];
}

- (void)releaseDisplayObjects {
    NSLog(@"VDM: Releasing display objects...");

    // `destroy` takes the notch display away also when an autorelease pool still
    // holds the object.
    if (_notchDisplay) {
        NSLog(@"VDM: Removing the notch display %u", _notchDisplay.displayID);
        [_notchDisplay destroy];
        [_notchDisplay release];
        _notchDisplay = nil;
    }

    if (_notchParts) {
        [_notchParts release];
        _notchParts = nil;
    }

    // Release in reverse order of creation
    if (_display) {
        NSLog(@"VDM: Releasing _display %p", _display);
        [_display release];
        _display = nil;
    }

    if (_modesArray) {
        [_modesArray release];
        _modesArray = nil;
    }

    if (_mode) {
        [_mode release];
        _mode = nil;
    }

    if (_settings) {
        [_settings release];
        _settings = nil;
    }

    if (_descriptor) {
        [_descriptor release];
        _descriptor = nil;
    }

    if (_displayName) {
        [_displayName release];
        _displayName = nil;
    }

    _currentDisplayID = kCGNullDirectDisplay;
    NSLog(@"VDM: Display objects released");
}

- (void)resetAllMirroring {
    NSLog(@"VDM: resetAllMirroring called");
    CGDirectDisplayID displayList[32];
    uint32_t displayCount;

    CGError err = CGGetOnlineDisplayList(32, displayList, &displayCount);
    if (err != kCGErrorSuccess) return;

    for (uint32_t i = 0; i < displayCount; i++) {
        CGDirectDisplayID displayID = displayList[i];
        CGDirectDisplayID mirrorOf = CGDisplayMirrorsDisplay(displayID);
        if (mirrorOf == kCGNullDirectDisplay) continue;
        // Only break mirror sets that involve one of OUR virtual displays.
        // Mirroring the user configured between two of their own displays is
        // none of our business.
        if (!VDMIsOurVirtualDisplay(mirrorOf) &&
            !VDMIsOurVirtualDisplay(displayID)) {
            NSLog(@"VDM: Leaving unrelated mirror set alone (%u mirrors %u)", displayID, mirrorOf);
            continue;
        }
        [self stopMirroringForDisplay:displayID];
    }
    NSLog(@"VDM: Reset mirroring complete");
}

- (NSArray<NSDictionary *> *)listAllDisplays {
    NSMutableArray *displays = [NSMutableArray array];
    CGDirectDisplayID displayList[32];
    uint32_t displayCount;

    if (CGGetOnlineDisplayList(32, displayList, &displayCount) != kCGErrorSuccess) {
        return displays;
    }

    for (uint32_t i = 0; i < displayCount; i++) {
        CGDirectDisplayID displayID = displayList[i];
        CGDisplayModeRef mode = CGDisplayCopyDisplayMode(displayID);
        if (mode) {
            [displays addObject:@{
                @"id": @(displayID),
                @"width": @(CGDisplayModeGetWidth(mode)),
                @"height": @(CGDisplayModeGetHeight(mode)),
                @"isMain": @(CGDisplayIsMain(displayID)),
                @"isBuiltin": @(CGDisplayIsBuiltin(displayID)),
                @"mirrorOf": @(CGDisplayMirrorsDisplay(displayID)),
                @"isVirtual": @(displayID == _currentDisplayID)
            }];
            CGDisplayModeRelease(mode);
        }
    }
    return displays;
}

- (CGDirectDisplayID)mainDisplayID {
    return CGMainDisplayID();
}

- (BOOL)isVirtualDisplay:(CGDirectDisplayID)displayID {
    return displayID == _currentDisplayID;
}

#pragma mark - EDID Chromaticity Reading

- (BOOL)getChromaticityForDisplay:(CGDirectDisplayID)displayID
                            redX:(CGFloat *)redX redY:(CGFloat *)redY
                          greenX:(CGFloat *)greenX greenY:(CGFloat *)greenY
                           blueX:(CGFloat *)blueX blueY:(CGFloat *)blueY
                          whiteX:(CGFloat *)whiteX whiteY:(CGFloat *)whiteY {

    uint32_t targetVendor = CGDisplayVendorNumber(displayID);
    uint32_t targetProduct = CGDisplayModelNumber(displayID);
    NSLog(@"VDM: Reading EDID chromaticity for display %u (vendor=%u, product=%u)",
          displayID, targetVendor, targetProduct);

    // Strategy 1: Apple Silicon — read DisplayAttributes from IOMobileFramebufferShim.
    // On Apple Silicon Macs, display metadata (including parsed EDID chromaticity)
    // lives in the DisplayAttributes dictionary on IOMobileFramebufferShim services.
    io_iterator_t iter;
    kern_return_t kr = IOServiceGetMatchingServices(kIOMainPortDefault,
                                                     IOServiceMatching("IOMobileFramebufferShim"),
                                                     &iter);
    if (kr == KERN_SUCCESS) {
        io_service_t service;
        while ((service = IOIteratorNext(iter)) != 0) {
            CFDictionaryRef attrs = IORegistryEntryCreateCFProperty(
                service, CFSTR("DisplayAttributes"), kCFAllocatorDefault, 0);
            IOObjectRelease(service);
            if (!attrs) continue;

            CFDictionaryRef productAttrs = CFDictionaryGetValue(attrs, CFSTR("ProductAttributes"));
            if (!productAttrs) { CFRelease(attrs); continue; }

            uint32_t vendor = 0, product = 0;
            CFNumberRef numRef;

            numRef = CFDictionaryGetValue(productAttrs, CFSTR("LegacyManufacturerID"));
            if (numRef) CFNumberGetValue(numRef, kCFNumberSInt32Type, &vendor);

            numRef = CFDictionaryGetValue(productAttrs, CFSTR("ProductID"));
            if (numRef) CFNumberGetValue(numRef, kCFNumberSInt32Type, &product);

            if (vendor != targetVendor || product != targetProduct) {
                CFRelease(attrs);
                continue;
            }

            // Found the matching display — extract chromaticity
            CFDictionaryRef chroma = CFDictionaryGetValue(attrs, CFSTR("Chromaticity"));
            CFDictionaryRef wp = CFDictionaryGetValue(attrs, CFSTR("DefaultWhitePoint"));

            if (chroma && wp) {
                CFDictionaryRef red = CFDictionaryGetValue(chroma, CFSTR("Red"));
                CFDictionaryRef green = CFDictionaryGetValue(chroma, CFSTR("Green"));
                CFDictionaryRef blue = CFDictionaryGetValue(chroma, CFSTR("Blue"));

                if (red && green && blue) {
                    *redX   = cfDictGetFixed16(red,   CFSTR("X"));
                    *redY   = cfDictGetFixed16(red,   CFSTR("Y"));
                    *greenX = cfDictGetFixed16(green, CFSTR("X"));
                    *greenY = cfDictGetFixed16(green, CFSTR("Y"));
                    *blueX  = cfDictGetFixed16(blue,  CFSTR("X"));
                    *blueY  = cfDictGetFixed16(blue,  CFSTR("Y"));
                    *whiteX = cfDictGetFixed16(wp,    CFSTR("X"));
                    *whiteY = cfDictGetFixed16(wp,    CFSTR("Y"));

                    NSLog(@"VDM: EDID chromaticity (DisplayAttributes):");
                    NSLog(@"VDM:   Red:   (%.4f, %.4f)", *redX, *redY);
                    NSLog(@"VDM:   Green: (%.4f, %.4f)", *greenX, *greenY);
                    NSLog(@"VDM:   Blue:  (%.4f, %.4f)", *blueX, *blueY);
                    NSLog(@"VDM:   White: (%.4f, %.4f)", *whiteX, *whiteY);

                    CFRelease(attrs);
                    IOObjectRelease(iter);
                    return YES;
                }
            }
            CFRelease(attrs);
        }
        IOObjectRelease(iter);
    }

    // Strategy 2: Intel fallback — read raw EDID from IODisplayConnect services.
    kr = IOServiceGetMatchingServices(kIOMainPortDefault,
                                       IOServiceMatching("IODisplayConnect"),
                                       &iter);
    if (kr == KERN_SUCCESS) {
        io_service_t service;
        while ((service = IOIteratorNext(iter)) != 0) {
            CFDataRef edidData = IORegistryEntryCreateCFProperty(
                service, CFSTR("IODisplayEDID"), kCFAllocatorDefault, 0);
            IOObjectRelease(service);
            if (!edidData) continue;

            const UInt8 *bytes = CFDataGetBytePtr(edidData);
            CFIndex len = CFDataGetLength(edidData);

            if (len >= 12) {
                // EDID manufacturer ID: bytes 8-9 (big-endian PnP compressed ASCII)
                uint16_t mfg  = ((uint16_t)bytes[8] << 8) | bytes[9];
                // EDID product code: bytes 10-11 (little-endian)
                uint16_t prod = ((uint16_t)bytes[11] << 8) | bytes[10];

                if (mfg == targetVendor && prod == targetProduct && len >= 35) {
                    // EDID chromaticity: bytes 25-34 (10-bit values, /1024)
                    UInt8 b25 = bytes[25], b26 = bytes[26];
                    uint16_t rx = ((uint16_t)bytes[27] << 2) | ((b25 >> 6) & 0x03);
                    uint16_t ry = ((uint16_t)bytes[28] << 2) | ((b25 >> 4) & 0x03);
                    uint16_t gx = ((uint16_t)bytes[29] << 2) | ((b25 >> 2) & 0x03);
                    uint16_t gy = ((uint16_t)bytes[30] << 2) | ((b25 >> 0) & 0x03);
                    uint16_t bx = ((uint16_t)bytes[31] << 2) | ((b26 >> 6) & 0x03);
                    uint16_t by = ((uint16_t)bytes[32] << 2) | ((b26 >> 4) & 0x03);
                    uint16_t wx = ((uint16_t)bytes[33] << 2) | ((b26 >> 2) & 0x03);
                    uint16_t wy = ((uint16_t)bytes[34] << 2) | ((b26 >> 0) & 0x03);

                    *redX   = (CGFloat)rx / 1024.0;
                    *redY   = (CGFloat)ry / 1024.0;
                    *greenX = (CGFloat)gx / 1024.0;
                    *greenY = (CGFloat)gy / 1024.0;
                    *blueX  = (CGFloat)bx / 1024.0;
                    *blueY  = (CGFloat)by / 1024.0;
                    *whiteX = (CGFloat)wx / 1024.0;
                    *whiteY = (CGFloat)wy / 1024.0;

                    NSLog(@"VDM: EDID chromaticity (IODisplayEDID):");
                    NSLog(@"VDM:   Red:   (%.4f, %.4f)", *redX, *redY);
                    NSLog(@"VDM:   Green: (%.4f, %.4f)", *greenX, *greenY);
                    NSLog(@"VDM:   Blue:  (%.4f, %.4f)", *blueX, *blueY);
                    NSLog(@"VDM:   White: (%.4f, %.4f)", *whiteX, *whiteY);

                    CFRelease(edidData);
                    IOObjectRelease(iter);
                    return YES;
                }
            }
            CFRelease(edidData);
        }
        IOObjectRelease(iter);
    }

    NSLog(@"VDM: WARNING - Could not read chromaticity for display %u", displayID);
    return NO;
}

#pragma mark - Color-Matched Virtual Display Creation

- (CGDirectDisplayID)createVirtualDisplayWithWidth:(unsigned int)width
                                            height:(unsigned int)height
                                               ppi:(unsigned int)ppi
                                             hiDPI:(BOOL)hiDPI
                                              name:(NSString *)name
                                       refreshRate:(double)refreshRate
                              matchingDisplay:(CGDirectDisplayID)targetDisplayID {

    NSLog(@"VDM: Creating virtual display matching physical display %u", targetDisplayID);

    CGFloat rX, rY, gX, gY, bX, bY, wX, wY;
    CGPoint white, red, green, blue;

    if ([self getChromaticityForDisplay:targetDisplayID
                                  redX:&rX redY:&rY
                                greenX:&gX greenY:&gY
                                 blueX:&bX blueY:&bY
                                whiteX:&wX whiteY:&wY]) {
        NSLog(@"VDM: Using target display's EDID chromaticity → identity ColorSync transform");
        white = CGPointMake(wX, wY);
        red   = CGPointMake(rX, rY);
        green = CGPointMake(gX, gY);
        blue  = CGPointMake(bX, bY);
    } else {
        NSLog(@"VDM: WARNING - EDID read failed, falling back to sRGB primaries");
        white = CGPointMake(0.3127, 0.3290);
        red   = CGPointMake(0.6400, 0.3300);
        green = CGPointMake(0.3000, 0.6000);
        blue  = CGPointMake(0.1500, 0.0600);
    }

    [_notchFailure release];
    _notchFailure = nil;
    if (_notchMenuBarEnabled) {
        CGDirectDisplayID notchID = [self _createNotchDisplayWithWidth:width height:height ppi:ppi
                                                                 hiDPI:hiDPI name:name refreshRate:refreshRate
                                                            whitePoint:white
                                                            redPrimary:red
                                                          greenPrimary:green
                                                           bluePrimary:blue];
        if (notchID != kCGNullDirectDisplay) return notchID;
        // It did not work. The normal display below takes its place, so the setup goes on.
    }

    return [self _createDisplayInternalWithWidth:width height:height ppi:ppi
                                          hiDPI:hiDPI name:name refreshRate:refreshRate
                                     whitePoint:white
                                     redPrimary:red
                                   greenPrimary:green
                                    bluePrimary:blue];
}

#pragma mark - HDR control (Beta)

// SkyLight exposes per-display HDR control that stays in sync with the
// System Settings ▸ Displays "High Dynamic Range" checkbox. SkyLight is a
// private framework, so we resolve the symbols at runtime rather than link it.
typedef bool (*SLHDRQueryFn)(CGDirectDisplayID);
typedef int  (*SLHDRSetFn)(CGDirectDisplayID, bool);

static void *VDMSkyLightHandle(void) {
    static void *handle = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
        if (!handle) {
            NSLog(@"VDM: WARNING - could not dlopen SkyLight for HDR control");
        }
    });
    return handle;
}

- (BOOL)displaySupportsHDR:(CGDirectDisplayID)displayID {
    SLHDRQueryFn fn = (SLHDRQueryFn)dlsym(VDMSkyLightHandle(), "SLSDisplaySupportsHDRMode");
    return fn ? (fn(displayID) ? YES : NO) : NO;
}

- (BOOL)isHDREnabledForDisplay:(CGDirectDisplayID)displayID {
    SLHDRQueryFn fn = (SLHDRQueryFn)dlsym(VDMSkyLightHandle(), "SLSDisplayIsHDRModeEnabled");
    return fn ? (fn(displayID) ? YES : NO) : NO;
}

- (BOOL)setHDREnabled:(BOOL)enabled forDisplay:(CGDirectDisplayID)displayID {
    SLHDRSetFn fn = (SLHDRSetFn)dlsym(VDMSkyLightHandle(), "SLSDisplaySetHDRModeEnabled");
    if (!fn) {
        NSLog(@"VDM: ERROR - SLSDisplaySetHDRModeEnabled unavailable");
        return NO;
    }
    int rc = fn(displayID, enabled ? true : false);
    NSLog(@"VDM: setHDREnabled(%d) for display %u -> rc=%d", enabled, displayID, rc);
    return rc == 0;
}

@end
