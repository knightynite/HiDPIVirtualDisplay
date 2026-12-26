# G9 Helper

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform: macOS](https://img.shields.io/badge/Platform-macOS%2012%2B-lightgrey.svg)](https://www.apple.com/macos/)

Menu bar app that gets you HiDPI (Retina) rendering on the Samsung Odyssey G9 and other monitors that macOS won't give it to natively.

macOS gates HiDPI on pixel density, so big monitors like the G9 don't qualify — you're stuck with either tiny native-res text or blurry scaled rendering. G9 Helper works around this by creating a virtual display with the HiDPI flag set, then mirroring it to your physical monitor. macOS renders at 2x into the virtual framebuffer, and you get sharp text at whatever effective resolution you pick.

## Supported Monitors

| Monitor | Native Resolution | Recommended Setting |
|---------|------------------|---------------------|
| Samsung Odyssey G9 57" | 7680x2160 | 5120x1440 HiDPI |
| Samsung Odyssey G9 49" | 5120x1440 | 3840x1080 HiDPI |
| 34" Ultrawide | 3440x1440 | 2293x960 HiDPI |
| 4K Displays | 3840x2160 | 2560x1440 HiDPI |

Should work with any external display, though it was built for the G9.

## Install

### Homebrew

```bash
brew install knightynite/g9-helper/g9-helper
```

Recent Homebrew versions refuse third-party taps until you mark them trusted. If `brew install` or `brew upgrade` stops with an "untrusted tap" error, run this once and try again:

```bash
brew trust knightynite/g9-helper
```

### Manual

Grab [`G9.Helper-v1.3.0.dmg`](https://github.com/knightynite/HiDPIVirtualDisplay/releases/download/v1.3.0/G9.Helper-v1.3.0.dmg) from [Releases](https://github.com/knightynite/HiDPIVirtualDisplay/releases), open it, drag to Applications.

To update, with the DMG or with Homebrew, quit G9 Helper from its menu first and open it again after the update. While the old version runs, the new one closes itself and shows no message. **Quit** clears the active preset, so choose your preset again.

The app is signed and notarized by Apple. macOS asks once before it opens a downloaded app. Choose **Open**.

### Build from source

```bash
git clone https://github.com/knightynite/HiDPIVirtualDisplay.git
cd HiDPIVirtualDisplay/App
./build.sh
cp -r "build/G9 Helper.app" /Applications/
```

## Usage

Click the display icon in your menu bar, pick your monitor, pick a resolution preset. Takes a few seconds to apply. To turn it off, select **Disable HiDPI** from the same menu.

### Custom scale

Every monitor submenu has a **Custom Scale...** option — it opens a slider for any factor between 1.1x and 2.0x. The resolution preview updates as you drag.

### HDR (beta)

If your monitor supports HDR, G9 Helper can keep it enabled across logins and reconnects, which macOS otherwise resets on every login. Hold Option, open the menu, go to **Settings**, and turn on **Keep HDR On (Beta)**. It is off by default and stays hidden unless you hold Option. Note that HDR makes the SDR desktop look dimmer and warmer, so it suits HDR video and games more than plain desktop and text work. The app does not apply this setting to the 2.0x presets or to **5120x1440 at 1x**. For those, set HDR in **System Settings > Displays**.

## Keep external as main display

If you make your external monitor the primary display (the one with the menu bar), macOS moves it back to the built-in screen after every sleep/wake. Open the menu, go to **Settings**, and turn on **Keep External as Main Display**. G9 Helper then re-asserts your external monitor as the main display whenever it sets up the mirror, including after waking from sleep. It is off by default. The 2.0x presets and **5120x1440 at 1x** use no mirror, so the app does not apply this setting to them. For those, set the main display in **System Settings > Displays**. macOS can move it back after a sleep.

With a second display, 1.3.0 also puts back the main display that it saved. So the monitor can stay the main display after you turn this setting off. To change that, choose another main display in **System Settings > Displays** while the preset is on. I saw this in a simulation of the code, not on a Mac.

## Monitor and Diagnostics menus

The app reads your monitor and your connection each time you open one of these submenus. They work with HiDPI on or off.

**Monitor Controls (Experimental)**, new in 1.3.0, holds the controls. The menu shows it only for a Samsung G9. The app reads a Samsung monitor as a G9 from its native size (7680x2160 or 5120x1440) or from a product ID of the 57" G9. With a G9 as the only external monitor, the commands go to the G9. See Known issues for a second external monitor.

- **Brightness, Contrast, Volume.** Sliders that set the monitor's own controls over DDC/CI. They appear only when the monitor answers. On the 57" G9 that means the Mac's built-in HDMI port. See Known issues for DisplayPort.

**Diagnostics** holds the readout, for every monitor:

- **Link.** The DisplayPort link rate and lane count that macOS negotiated, and the bit rate that link can carry. If the link trained on fewer lanes than the port has, the menu tells you to check the cable, dock or adapter. This is the negotiated rate. It is not a signal-quality test of the cable.
- **Built-in HDMI.** macOS reports only the link inside the Mac, between the chip and its HDMI converter. It does not report the rate on the HDMI cable. The menu shows the monitor's own HDMI limit from its EDID.
- **Pink flashes.** An estimate from your preset, refresh rate and chip, with the current GPU load. The app cannot detect the flashes, so treat this as guidance. The numbers behind it are under Troubleshooting. With **Stream in Place of Mirror** on, this estimate is still for the mirror, so ignore it.

About 12 seconds after a fractional preset is set up, the same readout goes to `/tmp/g9helper.log`, on a line with `Monitor:`. Paste that line into a bug report.

## Resolution Presets

### Samsung G9 57" (7680x2160)

| Preset | Scale | Notes |
|--------|-------|-------|
| 6144x1728 | 1.25x | More space |
| 5908x1662 | 1.3x | |
| 5632x1584 | 1.36x | |
| 5486x1543 | 1.4x | |
| 5297x1490 | 1.45x | |
| 5120x1440 | 1.5x | Recommended — best balance |
| 4800x1350 | 1.6x | Slightly larger UI |
| 4389x1234 | 1.75x | |
| 3840x1080 | 2.0x | Larger text. The monitor's own mode, no mirror |
| 5120x1440 at 1x | none | Not HiDPI. The monitor's own mode, no mirror |

### Samsung G9 49" (5120x1440)

| Preset | Notes |
|--------|-------|
| 3840x1080 | Recommended |
| 2560x720 | Native 2x |

## Monitor-aware auto-apply

When you apply a preset, G9 Helper remembers which monitor was connected (by vendor and model ID). Auto-apply on reconnect, crash recovery, and wake-from-sleep will only activate if the same monitor is plugged in. If you connect a different monitor while the app waits for the saved one, the app stays idle and does not wait any more. Choose the preset again when the saved monitor is back. If a different monitor is connected when the saved monitor goes away, the app can put the mirror on that monitor. See [Known issues & limitations](#known-issues--limitations). Manually applying a preset on a new monitor updates the binding.

## Auto-start & crash recovery

The app uses private macOS APIs for the virtual display stuff, and those APIs can occasionally crash. So there's a built-in restart mechanism:

**Settings > Start at Login** — this installs a launchd agent that auto-restarts the app after a crash, restores your last preset, and cleans up any orphaned virtual displays.

If you built from source, you can also do it from the command line:

```bash
cd /path/to/HiDPIVirtualDisplay/App
./install-launchd.sh install    # enable
./install-launchd.sh uninstall  # disable
```

## Requirements

- macOS 12+ (Monterey or later)
- Universal binary, runs on both Apple Silicon and Intel Macs
- Apple Silicon output limits depend on the chip and the port. Base M1/M2/M3 top out at 6K (6144px wide) over Thunderbolt. The 57" G9 ran at 120 Hz over DisplayPort on the base M5, the base M6, the M4 Max and the M5 Ultra that I tested. A user reports 7680x2160 at 120 Hz on a base M4 (#20). Some ports have lower limits. For example, Apple lists 4K at 60 Hz for the HDMI port of the 2021 MacBook Pro
- Intel support came in 1.2.1, and a user confirmed it on a 2019 Mac Pro (#9). I did not test 1.3.0 on an Intel Mac. If you hit a problem, please open an issue

## Known issues & limitations

- Uses private macOS APIs — could break with future macOS updates
- HDR is beta. It can be kept on across logins from Settings (hold Option), but it dims and warms the SDR desktop, which is normal HDR behavior on this panel
- Since 1.2.3, sleep/wake and brief monitor dropouts keep the existing setup (and your window layout) instead of rebuilding it; if HiDPI ever fails to come back, re-apply the preset from the menu. Do the same if the text is softer or the refresh rate is lower after a dropout. This helps only when macOS offers the full size of the monitor again
- Switching presets or disabling HiDPI briefly restarts the app (virtual displays can only be fully torn down when the process exits)
- Refresh rate is auto-detected; if your monitor flickers, set it manually under Settings > Refresh Rate. With the 2.0x presets and **5120x1440 at 1x**, choose the preset again after you change the rate
- Since 1.2.6, resolution wins over refresh rate. If your cable or port can't carry the panel's native resolution at the rate you picked, the app uses the fastest rate that *does* run at native instead of shrinking the desktop. Bandwidth-limited HDMI links hit this most often
- Adaptive Sync (VRR) can stay enabled in the monitor's OSD, but the panel is always driven at a fixed rate while HiDPI is active — variable refresh isn't usable while mirroring a fixed-rate virtual display (it breaks the hardware cursor). If the monitor offers its top rate only as a variable mode, the app uses the fastest *fixed* rate at native resolution instead, which may be lower. Turning Adaptive Sync off in the OSD lets the app pick the panel's top fixed rate, as long as the link can carry it
- A user with a base M4 could not see the pointer on the 57" G9 while a preset was active, with Adaptive Sync off (#20). A slightly larger pointer in **System Settings > Accessibility > Display > Pointer size** made it visible. 1.3.0 does not correct this. I did not test it, because my tests ran with Adaptive Sync on
- Every fractional preset mirrors a larger virtual display, and macOS scales it down to the panel. That trades a little sharpness for smaller text. The 2.0x presets and **5120x1440 at 1x** do not mirror: the app sets the monitor to one of its own modes and macOS remembers it. If the log shows a `native` size that is smaller than a 2.0x preset needs, that preset still uses the mirror
- A fractional preset at 120 Hz can use much GPU time, and the amount depends on how much of the desktop changes. I measured the 5120x1440 preset at 120 Hz on an M4 Max in several sessions. The GPU was busy about 5% of the time with a nearly still desktop. With a moving page or active windows, it was busy from about 20% to about 60% of the time. At 60 Hz (**Settings > Refresh Rate**) the desktop and the text stay the same. Two of the sessions compared the rates, and the GPU load at 60 Hz was lower by a third or more. The cost is a 60 Hz pointer and 60 Hz scrolling in every preset, because the setting applies to all of them
- Pink flashes can appear with the fractional presets at 120 Hz. See Troubleshooting and [docs/pink-flashes.md](docs/pink-flashes.md)
- **Settings > Stream in Place of Mirror (Experimental)**, new in 1.3.0, shows the virtual display on the monitor without the macOS mirror, which is where the pink flashes occur. It is off by default and needs macOS 14 and Screen Recording permission. It uses much more GPU time than the mirror and gives fewer than 120 updates each second. If it cannot run, the app uses the mirror
- The stream ends when the displays sleep. After the wake, the app uses the mirror and keeps the same virtual display, so the windows stay in their places. I tested this on the final code with 3 display sleeps of 45 seconds, with the 57" G9 as the only display. After each wake the monitor mirrored the virtual display again, and the app did not start again. A camera showed the same windows in the same places
- The stream also ends when another app sets the mode of the monitor, which a PowerPoint slide show does. When the app is on the mirror, apply the preset again to start the stream again. With a second display connected, the stream did not start in 4 tests, and the app used the mirror. In the code, the stream starts only when the virtual display is the main display, and the setup does not make it the main display. The log of each failed start agrees with that, but I did not confirm the cause with a test. I did not test the stream with a cable disconnect and reconnect. Measurements are in [docs/pink-flashes.md](docs/pink-flashes.md)
- An earlier 1.3.0 test build lost the app when the display slept with the stream on. The mirror did not start while the display was asleep, and the app stopped to start itself again. It did not come back, and the monitor was at its own 3840x1080 mode with no preset. I saw this in 1 sleep of the Mac and in 2 display sleeps of 45 seconds. Each time the app ran without the **Start at Login** agent
- The final code waits for the wake before it puts the mirror back. I tested the final code with display sleeps only. I did not test a sleep of the Mac with the stream on the final code. I also did not test a sleep with the **Start at Login** agent. If the app is gone after a wake, open it again and apply the preset
- On 1.2.7 and earlier the 2.0x preset did not hold on the base M5 and the base M6 I tested: the desktop falls back to 7680x2160 with very small text. 1.3.0 sets the monitor to its own 3840x1080 HiDPI mode for this preset. To leave that mode, choose another resolution in System Settings > Displays
- **Monitor Controls (Experimental)**, new in 1.3.0, sets the brightness, the contrast and the volume of a Samsung G9. The result depends on the connection. On the 57" G9 the panel answers DDC/CI over the Mac's built-in HDMI port, and it stays silent over a USB-C to DisplayPort cable. I measured both connections on an M4 Max. On an M5 Ultra I measured DisplayPort only, and the panel gave no answer there either. Over DisplayPort the EDID reads back, but no control code gets an answer and the panel ignores writes, so use the monitor's OSD there. The same panel answers DDC over DisplayPort on Linux with `ddcutil`, so the DisplayPort limit is on the macOS side
- The Monitor Controls menu has these three controls only. Use the OSD for the input, the picture mode and the other settings. I did not test the controls with a USB-C to HDMI adapter, with the 49" G9, or on an Intel Mac. The controls use the display service of Apple Silicon Macs, so I do not expect them on an Intel Mac
- I tested the Monitor Controls with a G9 as the only external monitor. The app sends the commands only to a Samsung monitor with the model of the G9 that it found. A monitor of another make gets no commands. The app does not tell two Samsung monitors of the same model apart. The three product IDs of the 57" G9 count as one model. If macOS puts the mirror on another Samsung monitor, a slider can reach that monitor
- I read these monitor rules in the code, and simulated tests cover the model check. I did not test them with a second monitor. I ran the sliders on the final code over HDMI, with the DisplayPort cable of the same G9 connected too. Brightness, contrast and volume changed, and the app read each new value from the monitor. A camera showed the picture change for brightness and contrast. I did not run the sliders on the final code with HDMI as the only cable
- If you connect the DisplayPort cable and the HDMI cable of one G9 to the same Mac, macOS shows the monitor as two displays. The app puts the mirror on one of them, and the other one stays as a second display at 7680x2160. The monitor shows one input only
- In my tests with both cables, the mirror went to the HDMI display while the monitor showed its DisplayPort input. The monitor then showed an empty desktop and no windows. The Monitor Controls used the HDMI connection and still changed the picture. If this occurs, unplug one cable or change the input on the monitor. After I unplugged the HDMI cable with 1.2.7 in use, the mirror was on the DisplayPort display at 5120x1440. That test did not start from the empty desktop and did not use 1.3.0, and I did not test the input change
- While a preset is active, 1.3.0 keeps the virtual display at the size of the preset. If another app changes that size, the app sets it back. A PowerPoint slide show does this on my M4 Max. At the start of a show, PowerPoint set the virtual display to 800x600, and the app set the size back in about 2 seconds. On 1.2.7 that size stayed, and macOS used it again at each start of the preset. The same check sets back a size that you choose for the virtual display in System Settings, and I did not test that case
- I tested the slide show case on earlier 1.3.0 test builds, with 2 shows of a blank presentation. In the second show, a camera took 30 pictures of the monitor, one each 4 seconds. A window that stayed open had the same place and height in 29 of them, before, during and after the show. In the first picture, a PowerPoint window covered a part of it. Pictures that are 4 seconds apart cannot show the short time at 800x600
- After another app changes the display modes, the monitor can stay out of the mirror for some seconds. In most of my replay tests it stayed out until the program that made the change ended. The longest time was 14 seconds
- In each setup, 1.3.0 checks the monitor again just before it attaches the mirror. A contributor wrote this check (#22). If the monitor went offline, or changed its native size or its refresh rate, the app stops that setup. With **Auto-Apply on Reconnect** on, and no second external monitor, the app starts the setup again by itself, which took about 10 seconds in my test. With the setting off, the app made no new setup, and its log told me to apply the preset from the menu
- I tested each case of this check 2 times. To cause the stop, I changed the **Refresh Rate** setting during the setup. I did not test the check with a real wake from sleep. The app can also attach the mirror again to the same virtual display, for example after a short loss of the monitor. It does not make this check then
- With more than one display, 1.3.0 saves the arrangement of the other displays and puts it back after it creates the virtual display again. It saves one arrangement for each preset size. The first time you use a preset, macOS places the displays. The app also saves which display is the main display, and puts that back too. A contributor wrote this (#15)
- I tested the arrangement on a 57" G9 with the MacBook display as the second display. It came back after a restart of the app, a preset change and a refresh rate change. A display sleep did not change it. All four tests ran on earlier 1.3.0 test builds. After them, the code that saves the main display changed, and I tested that change with the G9 as the only display
- The app puts the arrangement back at three times. After it sets up the preset, and after it attaches the mirror again, it waits about 2 seconds. After a wake of the Mac, it takes 5 seconds or more. In a simulation, the app did not put it back in some cases after the monitor was away for some seconds. If that occurs, arrange the displays again in **System Settings > Displays**
- A second display can come online after that, for example when you open the MacBook lid. That display stays where macOS puts it, and the app can save that place. I read this in the code and did not test it. If it occurs, arrange the displays again in **System Settings > Displays**
- With two or more other displays, 1.3.0 can put them in the wrong place after a wake, a preset change or another restart of the app. This occurs when two of them are the same model with the same serial number. It can also occur when one of them was off, for example with the MacBook lid closed. The main display can change then too
- If that occurs, arrange the displays again in **System Settings > Displays**. With two monitors of the same model and serial number, it occurs again at the next wake. I saw this in a simulation of the code, and I did not test a third display. Version 1.2.7 did not do this in the same simulation
- I tested 3 sleeps of the Mac on an earlier 1.3.0 test build, with the mirror. Two sleeps had the MacBook display as the second display, and one had the G9 alone. In each one the display was off for 90 to 95 seconds. The Mac slept in parts with short wakes between them. The longest part was 72 seconds in one sleep, and 27 to 38 seconds in the other two. I did not test an overnight sleep or a third display
- After each of the 3 sleeps, the app found the G9 again in 8 seconds or less, and it kept the same virtual display. The arrangement, the main display and the resolution were the same as before the sleep. In these sleeps macOS did not move a display, so the app had nothing to put back. The app also did not create the virtual display again, so the monitor check before the mirror did not run
- I unplugged the monitor cable for 35 seconds and connected it again. The app kept the saved arrangement, and the second display was in the same place after the reconnect. With **Keep External as Main Display** on, the monitor was the main display again. I tested this 1 time, on an earlier 1.3.0 test build
- On an M5 Ultra, with the G9 as the only display, the monitor disconnected 2 times in the first night with the final code. It was away for about 10 minutes, and then for more than 6 hours. The Mac was awake. The next night it disconnected one more time, for more than 11 hours. Each time the app put 5120x1440 at 120 Hz back by itself, about 10 seconds after the monitor returned
- During a PowerPoint slide show with a second display, PowerPoint sets the monitor to 1920x1080. The monitor returns to the preset when the show ends, and the app then puts the arrangement back. I tested this with 3 shows of a blank presentation and the MacBook display as the main display. In 1 more show, the monitor was the main display. PowerPoint then set the virtual display to 800x600, and the app set the size back in 1 second. I did not look at the monitor during these shows. They ran on earlier 1.3.0 test builds
- A second display can become a part of the mirror when the app starts, after a preset change, or after a cable reconnect. It then shows a copy of the monitor's desktop, and pink flashes can show on that copy. I saw this when macOS had the second display as a mirror of the monitor while the app was off
- To correct it, take the second display out of the mirror. I did that with a display tool. The **Use as** setting in **System Settings > Displays** is the usual way, and I did not test it. Version 1.2.7 did the same at 3 starts on my M4 Max. Before those starts, my tests changed what macOS stores for these displays
- With a second external monitor, the app can lose the G9. If the G9 goes away and the other monitor stays on, the app puts the mirror on the other monitor. When the G9 comes back, both show the same desktop. If the other monitor comes back before the G9, the app does not put the preset back. The same occurs if only the other monitor is there when the app starts
- A MacBook can sleep with the G9 and wake with another monitor. The virtual display then stays on, and the app can put it on that monitor. On some Macs, macOS takes the G9 out of its list of displays while the mirror runs. The app can then put the mirror on the other monitor some seconds after you choose a preset
- To correct these cases, connect the G9 and choose the preset again. Version 1.2.7 has the same problem. I saw this in simulated tests with the code of the app, not with a second external monitor
- If the mirror goes to the other monitor again some seconds later, disconnect that monitor, choose the preset again, and leave that monitor disconnected. This can occur on the Macs that take the G9 out of the list of displays. With the 57" G9 you can also keep both monitors and use **3840x1080 (2.0x)** or **5120x1440 at 1x**, which use no mirror. I read that last point in the code and did not test it
- With the G9 as the only monitor, the app can also give up. This occurs when the G9 comes back, goes away again in the next 4 seconds, and stays away for some seconds. Choose the preset again. This comes from the same simulated tests, and version 1.2.7 has the same problem

## Troubleshooting

**App won't open** — builds from 1.2.6 on are notarized and should open normally. If you are on an older build, or you built from source yourself, right-click the app, select "Open", and confirm in the security dialog.

**Resolution doesn't apply** — after a start, the app can wait up to 30 seconds before it puts your last preset back. You can also choose the preset again. If that does not help, disable HiDPI, wait a few seconds, try again.

**Phantom displays showing up in System Settings** — the app auto-cleans these on launch, but if you see extras, use **Clean Up Phantom Displays** from the menu bar.

**Flickering** — go to Settings > Refresh Rate and manually match your monitor (common with 165Hz/240Hz displays).

**Pink flashes around moving UI, often when Spotlight opens** — earlier versions of this README blamed the cable. That was wrong. The flashes come from the mirror that macOS uses to show the virtual display on the monitor. Spotlight and a busy GPU both bring them out.

I measured three Macs with a camera on a 57" G9 (November 2026, one run for each cell, Spotlight opened ten times):

| Setting | Base M5 | Base M6 | M4 Max |
|---------|---------|---------|--------|
| 5120x1440 preset, 120 Hz, Spotlight only | 6 | 0 | 0 |
| 5120x1440 preset, 120 Hz, GPU at 100% | 13 | 13 | 0 (see note) |
| 4389x1234 preset, 120 Hz, GPU at 100% | 13 to 15 | 5 | 8 |
| 5120x1440 preset, 60 Hz | 3 thin lines | 0 | 0 |
| The monitor's own 3840x1080 HiDPI mode | 0 | 0 | 0 |
| The monitor's own 5120x1440 mode at 1x | 0 | 0 | 0 |

Note: with the GPU at 100% the M4 Max delivered only about 20 new frames each second at 5120x1440, so there were few chances for a flash. An earlier session on that Mac did show flashes there: 6 to 13 in four runs at 120 Hz, and 11 in one run at 60 Hz.

What to do, most effective first:

1. Use **3840x1080 (2.0x)** or **5120x1440 at 1x** in the menu. Both set the monitor to one of its own modes. No virtual display, no mirror, no flashes in my tests.
2. Keep your fractional preset and set **Settings > Refresh Rate** to 60 Hz. This removed most flashes on the base M5 and the base M6. The base M5 still showed a few thin lines. On the M4 Max with a busy GPU, one run at 60 Hz still showed 11 flashes.
3. A smaller fractional preset did not help. A different cable did not help.

There is no setting that keeps 120 Hz, HiDPI text and a fractional scale without flashes. The full results, the limits of the test and the other known issues are in [docs/pink-flashes.md](docs/pink-flashes.md).

The **Diagnostics** menu shows an estimate for your current settings.

**Picture looks soft, or lower resolution than it should** — check `/tmp/g9helper.log` for the `Panel N: native ...` line. It prints the panel's native size and which refresh rates that panel actually offers at that size. If the rate you want isn't listed there, the link can't carry it at full resolution: try a different port or cable, or drop the rate. To rule out the mirror, use a preset that sets the monitor to its own mode. On the 57" G9 with `native 7680x2160`, that is **3840x1080 (2.0x)**. If the log of a 57" G9 says `native 5120x1440`, its 2.0x preset still uses the mirror, so use **5120x1440 at 1x**. On another monitor, use the 2.0x preset in the menu of that monitor.

**Brightness tools can't see the monitor** — while a virtual display is active, m1ddc, MonitorControl and DisplayBuddy may not list the panel at all (`m1ddc display list` comes back empty). G9 Helper's own **Monitor Controls** menu is not affected, because it talks to the panel directly. If the Monitor Controls menu says the controls are not available, the panel did not answer on that connection. See the note under Known issues. If brightness seems to drift on its own, turn off Eco Saving Plus in the OSD. The panel's adaptive backlight moves with the screen content.

## How it works

1. Creates a virtual display with the HiDPI flag and a 2x framebuffer
2. Mirrors the virtual display to your physical monitor
3. macOS renders at 2x into the virtual framebuffer
4. The framebuffer gets scaled to your monitor's native resolution

Built with Swift (UI) and Objective-C (display management). The VirtualDisplayManager is compiled without ARC (`-fno-objc-arc`) because the private CGVirtualDisplay APIs need manual memory control.

## Uninstall

1. Menu bar icon > Settings > toggle off **Start at Login**. If the app closes, open it again and repeat this step until the check mark is gone
2. Menu bar icon > **Quit**
3. Trash the app from /Applications

## License

MIT — free software, use at your own risk. This relies on undocumented macOS APIs that Apple could change at any time.

---

Made by AL in Dallas
