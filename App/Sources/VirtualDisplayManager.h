// VirtualDisplayManager.h
// Manages creation and lifecycle of virtual displays

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

/// The panel's native pixel grid — the largest pixel count it will accept,
/// measured in real pixels rather than points. Both the refresh-rate picker and
/// the mirror pin key off this, so they have to agree on one definition.
/// Returns NO when the panel reports no usable mode.
BOOL VDMNativePixelSize(CGDirectDisplayID displayID,
                        size_t * _Nullable outWidth,
                        size_t * _Nullable outHeight);

/// Whether a display mode is variable-refresh (Adaptive Sync / ProMotion).
/// With Adaptive Sync enabled in a monitor's OSD, macOS marks the top-rate
/// modes as VRR; they report the same size and (maximum) refresh rate as fixed
/// modes, so this is the only way to tell them apart. Both the refresh-rate
/// picker and the mirror pin must skip VRR modes: mirroring a fixed-rate
/// virtual source onto a variable-rate panel glitches the hardware cursor
/// plane (issue #7). Resolved from SkyLight at runtime; returns NO (fixed)
/// when the symbol is unavailable, matching pre-fix behavior.
BOOL VDMDisplayModeIsVRR(CGDirectDisplayID displayID, CGDisplayModeRef _Nullable mode);

/// Whether an app has captured the display, as some games in full screen do.
/// Until that app ends, macOS refuses each change of the displays by another app,
/// also of a display that is not captured (measured on macOS 27.2.1). NO when
/// macOS does not tell, and for an ID that is not a display.
BOOL VDMDisplayIsCaptured(CGDirectDisplayID displayID);

@interface VirtualDisplayManager : NSObject

/// Shared instance
+ (instancetype)sharedManager;

/// Currently active virtual display ID (or kCGNullDirectDisplay if none)
@property (nonatomic, readonly) CGDirectDisplayID currentDisplayID;

/// The notch menu bar option (experimental). When YES, the create method with
/// `matchingDisplay` makes a virtual display that macOS treats as a MacBook screen
/// with a notch, which has a tall menu bar. It uses private SkyLight classes. When
/// a step fails, the method makes the normal display.
@property (nonatomic, assign) BOOL notchMenuBarEnabled;

/// Whether this is macOS 15 or later with the private classes and methods for the
/// notch display.
+ (BOOL)notchMenuBarAvailable;

/// YES while the notch display is the current virtual display.
@property (nonatomic, readonly) BOOL notchDisplayInUse;

/// Why the last create made the normal display although `notchMenuBarEnabled` was
/// YES. Nil in all other cases.
@property (nonatomic, readonly, copy, nullable) NSString *notchFailure;

/// Create a virtual display with specified parameters
/// @param width Width in pixels
/// @param height Height in pixels
/// @param ppi Pixels per inch (affects physical size calculation)
/// @param hiDPI Whether to enable HiDPI mode
/// @param name Display name
/// @param refreshRate Refresh rate in Hz (default 60)
/// @return The CGDirectDisplayID of the created display, or kCGNullDirectDisplay on failure
- (CGDirectDisplayID)createVirtualDisplayWithWidth:(unsigned int)width
                                            height:(unsigned int)height
                                               ppi:(unsigned int)ppi
                                             hiDPI:(BOOL)hiDPI
                                              name:(NSString *)name
                                       refreshRate:(double)refreshRate;

/// Create a preset virtual display for Samsung G9 57" (7680x2160)
/// @param scaledResolution The "looks like" resolution (e.g., 3840x1080, 5120x1440)
/// @return The CGDirectDisplayID of the created display
- (CGDirectDisplayID)createG9VirtualDisplayWithScaledWidth:(unsigned int)scaledWidth
                                              scaledHeight:(unsigned int)scaledHeight;

/// Mirror a virtual display to a physical display
/// @param sourceDisplayID The virtual display ID (mirror source)
/// @param targetDisplayID The physical display ID (mirror target)
/// @return YES if successful
- (BOOL)mirrorDisplay:(CGDirectDisplayID)sourceDisplayID
            toDisplay:(CGDirectDisplayID)targetDisplayID;

/// Mirror a virtual display to a physical display, pinning the physical target
/// to a native-resolution mode at the requested refresh rate. This prevents
/// macOS from leaving the physical panel in a variable-refresh (Adaptive Sync)
/// scanout mode, which causes hardware-cursor glitches and effective refresh
/// rate downgrades when mirroring from a virtual source.
/// @param sourceDisplayID The virtual display ID (mirror source)
/// @param targetDisplayID The physical display ID (mirror target)
/// @param refreshRate Refresh rate in Hz to pin the physical target to
/// @return YES if successful
- (BOOL)mirrorDisplay:(CGDirectDisplayID)sourceDisplayID
            toDisplay:(CGDirectDisplayID)targetDisplayID
               atRate:(double)refreshRate;

/// Whether the panel advertises any Adaptive Sync (VRR) modes, i.e. Adaptive
/// Sync is enabled in the monitor's OSD.
- (BOOL)displayHasAdaptiveSync:(CGDirectDisplayID)displayID;

/// Re-assert the fixed-rate native mode on a mirrored Adaptive Sync panel.
/// The mirror call re-modes the target into a synthesized VRR mirror mode
/// that breaks the hardware cursor (issue #7); applying the fixed mode on top
/// of the SETTLED mirror repairs it. Call only once the target has dropped
/// out of the online display list (the deep hardware mirror forming) —
/// re-pinning while it is still online aborts that transition and leaves the
/// cursor drawn at the wrong scale and position.
/// Returns YES if the panel is (already or now) in the intended fixed mode.
- (BOOL)reassertFixedModeOnDisplay:(CGDirectDisplayID)displayID atRate:(double)refreshRate;

/// Whether the panel itself offers a fixed (non Adaptive Sync) desktop mode with
/// this point size and pixel size. Used to decide if a preset needs a virtual
/// display at all: a preset whose pixels equal the panel's own grid does not.
- (BOOL)panel:(CGDirectDisplayID)displayID
    hasModeWithPointWidth:(size_t)pointWidth pointHeight:(size_t)pointHeight
               pixelWidth:(size_t)pixelWidth pixelHeight:(size_t)pixelHeight;

/// Switch the panel to one of its own modes: no virtual display, no mirror.
/// Picks the fixed mode with the given point and pixel size at the requested
/// rate, or the fastest one when that rate is not offered at this size.
/// @return YES if the panel reads back in the chosen mode.
- (BOOL)setPanelMode:(CGDirectDisplayID)displayID
          pointWidth:(size_t)pointWidth pointHeight:(size_t)pointHeight
          pixelWidth:(size_t)pixelWidth pixelHeight:(size_t)pixelHeight
              atRate:(double)refreshRate;

/// Stop mirroring for a display
/// @param displayID The display to stop mirroring
/// @return YES if successful
- (BOOL)stopMirroringForDisplay:(CGDirectDisplayID)displayID;

/// Destroy a virtual display
/// @param displayID The display ID to destroy
- (void)destroyVirtualDisplay:(CGDirectDisplayID)displayID;

/// Destroy all virtual displays created by this manager
- (void)destroyAllVirtualDisplays;

/// Reset all display mirroring configurations
/// This stops mirroring on all non-builtin displays
- (void)resetAllMirroring;

/// List all active displays
- (NSArray<NSDictionary *> *)listAllDisplays;

/// Get the display ID of the main display
- (CGDirectDisplayID)mainDisplayID;

/// Check if a display is virtual
- (BOOL)isVirtualDisplay:(CGDirectDisplayID)displayID;

/// Read the chromaticity primaries from a physical display's EDID via IOKit.
/// Returns YES if successful, filling in the out parameters with CIE xy values.
/// When mirroring, the virtual display should use these exact primaries to avoid
/// expensive ColorSync color transforms on every frame.
- (BOOL)getChromaticityForDisplay:(CGDirectDisplayID)displayID
                          redX:(CGFloat *)redX redY:(CGFloat *)redY
                        greenX:(CGFloat *)greenX greenY:(CGFloat *)greenY
                         blueX:(CGFloat *)blueX blueY:(CGFloat *)blueY
                        whiteX:(CGFloat *)whiteX whiteY:(CGFloat *)whiteY;

/// Create a virtual display matching a target physical display's color profile.
/// Reads the target display's EDID primaries and uses them for the virtual display
/// so ColorSync can use an identity transform (no per-frame color conversion).
- (CGDirectDisplayID)createVirtualDisplayWithWidth:(unsigned int)width
                                            height:(unsigned int)height
                                               ppi:(unsigned int)ppi
                                             hiDPI:(BOOL)hiDPI
                                              name:(NSString *)name
                                       refreshRate:(double)refreshRate
                              matchingDisplay:(CGDirectDisplayID)targetDisplayID;

#pragma mark - HDR control (Beta)

/// Whether a physical display advertises HDR capability.
/// Apply HDR to the PHYSICAL mirror target, not the virtual display — the
/// virtual display reports no HDR support.
- (BOOL)displaySupportsHDR:(CGDirectDisplayID)displayID;

/// Whether HDR mode is currently enabled on a physical display.
- (BOOL)isHDREnabledForDisplay:(CGDirectDisplayID)displayID;

/// Enable or disable HDR mode on a physical display via the SkyLight path,
/// which keeps the System Settings "High Dynamic Range" checkbox in sync.
/// Returns YES on success.
- (BOOL)setHDREnabled:(BOOL)enabled forDisplay:(CGDirectDisplayID)displayID;

@end

NS_ASSUME_NONNULL_END
