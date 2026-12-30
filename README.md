# G9 Helper

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform: macOS](https://img.shields.io/badge/Platform-macOS%2012%2B-lightgrey.svg)](https://www.apple.com/macos/)

Menu bar app that gets you HiDPI (Retina) rendering on the Samsung Odyssey G9 and other monitors that macOS won't give it to natively.

macOS gates HiDPI on pixel density, so big monitors like the G9 don't qualify — you're stuck with either tiny native-res text or blurry scaled rendering. The 57" G9 is a special case. On an M4 Max and an M5 Ultra, macOS offers HiDPI on it, but only up to 3840x1080. G9 Helper works around this by creating a virtual display with the HiDPI flag set, then mirroring it to your physical monitor. macOS renders at 2x into the virtual framebuffer, and you get sharp text at whatever effective resolution you pick.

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
brew install knightynite/tap/g9-helper
```

Use the long name for the first installation. It has the GitHub user, the tap and the app, and Homebrew then trusts this app. After that, the short name is enough, for example `brew upgrade --cask g9-helper`.

Until December 30, 2026, the tap had the name `knightynite/g9-helper`. If you installed the app from there, your updates still work. Do not add the new tap too, because the short name then stops with an error about "multiple taps".

Homebrew 6 and later refuses third-party taps until you mark them trusted. If you installed the app with an older Homebrew, the short name stops with an "untrusted tap" error. Run this once and try again:

```bash
brew trust knightynite/g9-helper
```

### Manual

Grab [`G9.Helper-v1.3.2.dmg`](https://github.com/knightynite/HiDPIVirtualDisplay/releases/download/v1.3.2/G9.Helper-v1.3.2.dmg) from [Releases](https://github.com/knightynite/HiDPIVirtualDisplay/releases), open it, drag to Applications.

To update, with the DMG or with Homebrew, quit G9 Helper from its menu first and open it again after the update. On macOS 27, an old version can open again by itself after you quit it. Quit it one more time then. If you open the new version while the old one runs, a message tells you to quit the old one. After an update with Homebrew, this message does not come. **Quit** clears the active preset, so choose your preset again.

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

If your monitor supports HDR, G9 Helper can turn it on again after it sets up a preset. A user reports that macOS turns HDR off at each login (#6). I did not test this setting with a real login. Hold Option, open the menu, go to **Settings**, and turn on **Keep HDR On (Beta)**. It is off by default and stays hidden unless you hold Option. Note that HDR makes the SDR desktop look dimmer and warmer, so it suits HDR video and games more than plain desktop and text work. The app does not apply this setting to a preset that uses the monitor's own mode. These are the 2.0x presets, if the monitor offers its full size, and **5120x1440 at 1x**. For those, set HDR in **System Settings > Displays**.

## Keep external as main display

If you make your external monitor the primary display (the one with the menu bar), macOS can move it back to the built-in screen after a sleep. Open the menu, go to **Settings**, and turn on **Keep External as Main Display**. G9 Helper then re-asserts your external monitor as the main display whenever it sets up the mirror, including after waking from sleep. It is off by default. The 2.0x presets, if the monitor offers its full size, and **5120x1440 at 1x** use no mirror, so the app does not apply this setting to them. For those, set the main display in **System Settings > Displays**. macOS can move it back after a sleep.

With a second display, the app also puts back the main display that it saved. So the monitor can stay the main display after you turn this setting off. To change that, choose another main display in **System Settings > Displays** while the preset is on. I saw this in a simulation of the code, not on a Mac.

## Notch menu bar (experimental)

macOS gives a MacBook with a notch a taller menu bar. **Settings > Notch Menu Bar (Experimental)**, new in 1.3.1, gives the virtual display the same menu bar. Apps that use the notch area can then work on the monitor. The option is off by default and needs macOS 15. If a preset with a virtual display is on, a change restarts the app, and then the preset comes back.

- The middle of the menu bar stays free, because macOS keeps that space for a notch.
- An app in full screen can keep a black bar at the top, as on a MacBook.
- The option has no effect on the 2.0x presets and **5120x1440 at 1x**, because they use no virtual display. It is not available with **Stream in Place of Mirror**.
- It uses private macOS classes and the display IDs of an Apple screen, so a macOS update can end it. If the classes are gone, the option is not in the menu.
- If macOS refuses the notch display, the app makes the normal virtual display. The menu then says so, and the log has the reason. This can occur while an earlier notch display still exists, for example when the screens sleep. Apply the preset again to get the tall menu bar back.
- You can also turn the option off in Terminal: quit the app, and run `defaults write com.hidpi.virtualdisplay enableNotchMenuBar -bool false`.

Vladislav (@vsemkin97) wrote this option (#16), and reports a menu bar of 41 points in place of 24 at 4096x1152 on a 49" G9. I tested it on a base M6 Mac mini with macOS 27.2.1 and a simulated monitor. With the 5120x1440 preset, macOS gave the screen a menu bar of 49 points with the option on, and of 30 points with it off. The option held after a restart of the app and after monitor dropouts of 5 and 40 seconds. I did not look at it on a real monitor.

## Monitor and Diagnostics menus

The app reads your monitor and your connection each time you open one of these submenus. They work with HiDPI on or off.

**Monitor Controls (Experimental)**, new in 1.3, holds the controls. The menu shows it only for a Samsung G9. The app reads a Samsung monitor as a G9 from its native size (7680x2160 or 5120x1440) or from a product ID of the 57" G9. With a G9 as the only external monitor, the commands go to the G9. See Known issues for a second external monitor.

- **Brightness, Contrast, Volume.** Sliders that set the monitor's own controls over DDC/CI. They appear only when the monitor answers. On the 57" G9 that means the Mac's built-in HDMI port. See Known issues for DisplayPort.

**Diagnostics** holds the readout, for every monitor:

- **Link.** The DisplayPort link rate and lane count that macOS negotiated, and the bit rate that link can carry. If the link trained on fewer lanes than the port has, the menu tells you to check the cable, dock or adapter. This is the negotiated rate. It is not a signal-quality test of the cable.
- **Built-in HDMI.** macOS reports only the link inside the Mac, between the chip and its HDMI converter. It does not report the rate on the HDMI cable. The menu shows the monitor's own HDMI limit from its EDID.
- **Pink flashes.** An estimate from your preset, refresh rate and chip, with the current GPU load. The app cannot detect the flashes, so treat this as guidance. The numbers behind it are under Troubleshooting. While the stream runs, the menu shows no estimate, because the stream does not use the mirror.

About 12 seconds after a fractional preset is set up, the same readout goes to `/tmp/g9helper.log`, on a line with `Monitor:`. Paste that line into a bug report. The log has only the last three digits of the serial numbers of your displays. Lines that 1.3.0 or an older version wrote still have the full numbers. So delete `/tmp/g9helper.log` and `/tmp/g9helper.log.old` once after the update.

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

When you apply a preset, G9 Helper remembers which monitor was connected (by vendor, model and serial number). Auto-apply on reconnect, crash recovery, and wake-from-sleep will only activate if that monitor is plugged in, or a new one of the same model in its place. If you connect a different monitor while the app waits for the saved one, the app stays idle and keeps waiting. There is one exception. Some makers give each monitor the same serial number. Then the app can take another model of that maker for the saved monitor, but for a 57" G9 only a 32:9 model. It does that if it never saw the two together, or if both have the same native size. The preset then stays on that monitor, also when the first one is back. The next choice of a preset or the next start of the app can put it on the first one again. To move the preset, disconnect that monitor. If the preset does not move by itself, wait until the menu shows **No HiDPI active**, and then choose the preset again. The app can also take the two inputs of one monitor for two monitors, if both were connected at the same time with different native sizes. In that case, each time you change the cable, wait until the menu shows **No HiDPI active**, and then choose the preset again. Manually applying a preset on a new monitor updates the binding. There is one exception here too. While a Samsung monitor is saved, a G9 preset goes to a new monitor only if that monitor is wide. Here, wide means at least 3840 pixels in the width, and at least three times as wide as high.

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
- Intel support came in 1.2.1, and a user confirmed it on a 2019 Mac Pro (#9). I did not test 1.3 on an Intel Mac. If you hit a problem, please open an issue

## Known issues & limitations

- Uses private macOS APIs — could break with future macOS updates
- HDR is beta. The app can turn it on again after it sets up a preset (**Settings**, hold Option), and I did not test that with a real login. HDR dims and warms the SDR desktop, which is normal HDR behavior on this panel
- Since 1.2.3, sleep/wake and brief monitor dropouts keep the existing setup (and your window layout) instead of rebuilding it; if HiDPI ever fails to come back, re-apply the preset from the menu. Do the same if the text is softer or the refresh rate is lower after a dropout. This helps only when macOS offers the full size of the monitor again
- Switching presets or disabling HiDPI briefly restarts the app, which also removes the old virtual display
- On macOS 27, an older version can open again by itself right after you quit it. On the base M6 Mac mini, 1.3.0 did that after 3 of 8 quits, and 1.3.1 stayed closed after all 16 quits. If an older version comes back, quit it one more time
- Refresh rate is auto-detected; if your monitor flickers, set it manually under Settings > Refresh Rate. With the 2.0x presets and **5120x1440 at 1x**, choose the preset again after you change the rate
- Since 1.2.6, resolution wins over refresh rate. If your cable or port can't carry the panel's native resolution at the rate you picked, the app uses the fastest rate that *does* run at native instead of shrinking the desktop. Bandwidth-limited HDMI links hit this most often
- Adaptive Sync (VRR) can stay enabled in the monitor's OSD, but the panel is always driven at a fixed rate while HiDPI is active — variable refresh isn't usable while mirroring a fixed-rate virtual display (it breaks the hardware cursor). If the monitor offers its top rate only as a variable mode, the app uses the fastest *fixed* rate at native resolution instead, which may be lower. Turning Adaptive Sync off in the OSD lets the app pick the panel's top fixed rate, as long as the link can carry it
- A user with a base M4 could not see the pointer on the 57" G9 while a preset was active, with Adaptive Sync off (#20). A slightly larger pointer in **System Settings > Accessibility > Display > Pointer size** made it visible. The app does not correct this. I did not test it, because my tests with a real G9 ran with Adaptive Sync on
- Every fractional preset mirrors a larger virtual display, and macOS scales it down to the panel. That trades a little sharpness for smaller text. The 2.0x presets and **5120x1440 at 1x** do not mirror: the app sets the monitor to one of its own modes and macOS remembers it. If the log shows a `native` size that is smaller than a 2.0x preset needs, that preset still uses the mirror
- A fractional preset at 120 Hz can use much GPU time, and the amount depends on how much of the desktop changes. I measured the 5120x1440 preset at 120 Hz on an M4 Max in several sessions. The GPU was busy about 5% of the time with a nearly still desktop. With a moving page or active windows, it was busy from about 20% to about 60% of the time. At 60 Hz (**Settings > Refresh Rate**) the desktop and the text stay the same. Two of the sessions compared the rates, and the GPU load at 60 Hz was lower by a third or more. The cost is a 60 Hz pointer and 60 Hz scrolling in every preset, because the setting applies to all of them
- Pink flashes can appear with the fractional presets at 120 Hz. See Troubleshooting and [docs/pink-flashes.md](docs/pink-flashes.md)
- **Settings > Stream in Place of Mirror (Experimental)**, new in 1.3, shows the virtual display on the monitor without the macOS mirror, which is where the pink flashes occur. It is off by default and needs macOS 14 and Screen Recording permission. It uses much more GPU time than the mirror and gives fewer than 120 updates each second. If it cannot run, the app uses the mirror
- The stream ends when the displays sleep. After the wake, the app uses the mirror and keeps the same virtual display, so the windows stay in their places. I tested this on the 1.3.0 code with 3 display sleeps of 45 seconds, with the 57" G9 as the only display. After each wake the monitor mirrored the virtual display again, and the app did not start again. A camera showed the same windows in the same places
- The stream also ends when another app sets the mode of the monitor, which a PowerPoint slide show does. When the app is on the mirror, apply the preset again to start the stream again. With a second display connected, the stream did not start in 4 tests, and the app used the mirror. In the code, the stream starts only when the virtual display is the main display, and the setup does not make it the main display. The log of each failed start agrees with that, but I did not confirm the cause with a test. I did not test the stream with a cable disconnect and reconnect. Measurements are in [docs/pink-flashes.md](docs/pink-flashes.md)
- An earlier 1.3.0 test build lost the app when the display slept with the stream on. The mirror did not start while the display was asleep, and the app stopped to start itself again. It did not come back, and the monitor was at its own 3840x1080 mode with no preset. I saw this in 1 sleep of the Mac and in 2 display sleeps of 45 seconds. Each time the app ran without the **Start at Login** agent
- Since 1.3.0, the app waits for the wake before it puts the mirror back. I tested the 1.3.0 code with display sleeps only. I did not test a sleep of the Mac with the stream on that code. I also did not test a sleep with the **Start at Login** agent. If the app is gone after a wake, open it again and apply the preset
- On 1.2.7 and earlier the 2.0x preset did not hold on the base M5 and the base M6 I tested: the desktop falls back to 7680x2160 with very small text. The app now sets the monitor to its own 3840x1080 HiDPI mode for this preset. To leave that mode, choose another resolution in System Settings > Displays
- **Monitor Controls (Experimental)**, new in 1.3, sets the brightness, the contrast and the volume of a Samsung G9. The result depends on the connection. On the 57" G9 the panel answers DDC/CI over the Mac's built-in HDMI port, and it stays silent over a USB-C to DisplayPort cable. I measured both connections on an M4 Max. On an M5 Ultra I measured DisplayPort only, and the panel gave no answer there either. Over DisplayPort the EDID reads back, but no control code gets an answer and the panel ignores writes, so use the monitor's OSD there. The same panel answers DDC over DisplayPort on Linux with `ddcutil`, so the DisplayPort limit is on the macOS side
- The Monitor Controls menu has these three controls only. Use the OSD for the input, the picture mode and the other settings. I did not test the controls with a USB-C to HDMI adapter, with the 49" G9, or on an Intel Mac. The controls use the display service of Apple Silicon Macs, so I do not expect them on an Intel Mac
- I tested the Monitor Controls with a G9 as the only external monitor. The app sends the commands only to a Samsung monitor with the model of the G9 that it found. A monitor of another make gets no commands. The app does not tell two Samsung monitors of the same model apart. The three product IDs of the 57" G9 count as one model. If macOS puts the mirror on another Samsung monitor, a slider can reach that monitor
- I read these monitor rules in the code, and simulated tests cover the model check. I did not test them with a second monitor. I ran the sliders on the 1.3.0 code over HDMI, with the DisplayPort cable of the same G9 connected too. Brightness, contrast and volume changed, and the app read each new value from the monitor. A camera showed the picture change for brightness and contrast. I did not run the sliders on the 1.3.0 code with HDMI as the only cable
- If you connect the DisplayPort cable and the HDMI cable of one G9 to the same Mac, macOS shows the monitor as two displays. The app puts the mirror on one of them, and the other one stays as a second display at 7680x2160. The monitor shows one input only
- In my tests with both cables, the mirror went to the HDMI display while the monitor showed its DisplayPort input. The monitor then showed an empty desktop and no windows. The Monitor Controls used the HDMI connection and still changed the picture. If this occurs, unplug one cable or change the input on the monitor. After I unplugged the HDMI cable with 1.2.7 in use, the mirror was on the DisplayPort display at 5120x1440. That test did not start from the empty desktop and did not use 1.3, and I did not test the input change
- While a preset is active, the app keeps the virtual display at the size of the preset. If another app changes that size, the app sets it back. A PowerPoint slide show does this on my M4 Max. At the start of a show, PowerPoint set the virtual display to 800x600, and the app set the size back in about 2 seconds. On 1.2.7 that size stayed, and macOS used it again at each start of the preset. The same check sets back a size that you choose for the virtual display in System Settings, and I did not test that case
- I tested the slide show case on earlier 1.3.0 test builds, with 2 shows of a blank presentation. In the second show, a camera took 30 pictures of the monitor, one each 4 seconds. A window that stayed open had the same place and height in 29 of them, before, during and after the show. In the first picture, a PowerPoint window covered a part of it. Pictures that are 4 seconds apart cannot show the short time at 800x600
- Some games capture a display when they run in full screen. macOS then refuses each change of the displays by another app, also when the game uses a display that is not the monitor. So the app waits, keeps the preset, and puts the mirror back after the game. It does the same for the size of the virtual display and for the arrangement. While the monitor is without the preset, the menu shows **Waiting for an app in full screen**. To get your windows back before the game ends, choose **Disable HiDPI**. If the preset is not back a minute after a game, choose it again from the menu
- I tested this on a base M6 Mac mini with macOS 27.2.1, with simulated monitors, and with a test program in place of a game. The picture came back in less than a second when the end of the program was a display change. In these tests, macOS itself put the monitor back into the mirror, so they do not show the repair by the app. Without a display change, the app sees the end only at its next look, and it looks each 30 seconds. So this can take about 35 seconds. In my tests, the picture came back in about 8 seconds, and once in 13 seconds. The size of the virtual display came back in 28 seconds with 1.3.1, and in 6 to 7 seconds in three runs with 1.3.2. I did not test a real game
- A slide show can take the monitor out of the mirror for some seconds. The app puts it back, but macOS does not always keep it there. I replayed the display changes of PowerPoint on the 57" G9 with earlier 1.3.0 test builds. In most of those tests, the monitor stayed out of the mirror until the program ended, for up to 14 seconds. On the Mac mini with a simulated monitor, it was back in less than a second each time, with 1.3.0 too. So a simulated monitor does not show this fault. I did not repeat the test with 1.3.1 on a real monitor
- After another program sets the monitor to 60 Hz, for example for a game or a slide show, the monitor can stay at 60 Hz while the preset is on. I saw this with a simulated monitor and a test program in 2 of 11 runs. One run was with 1.3.1, and one with an earlier test build of 1.3.2. I did not test a change to 60 Hz on a real monitor. If it occurs, choose the preset again. In the code, that sets the rate again, but I did not test it
- In each setup, the app checks the monitor again just before it attaches the mirror. A contributor wrote this check (#22). If the monitor went offline, or changed its native size or its refresh rate, the app stops that setup. Since 1.3.2, it also stops when another monitor is there in its place. With **Auto-Apply on Reconnect** on, the app starts the setup again by itself, which took about 10 seconds in my test with a 1.3.0 test build. Since 1.3.2, it does that also for a new monitor. On the Mac mini with simulated monitors, the preset was back 4 to 7 seconds after the return of the monitor. With the setting off, the app made no new setup, and its log told me to apply the preset from the menu
- I tested each case of this check 2 times, on 1.3.0 test builds with the 57" G9. To cause the stop, I changed the **Refresh Rate** setting during the setup. I did not test the check with a real wake from sleep. The app can also attach the mirror again to the same virtual display, for example after a short loss of the monitor. It does not make this check then
- After three failed setups in a row, the app stops and tells you to apply the preset from the menu. Since 1.3.2, a monitor that goes away during a setup does not count as a failure. It has a count of its own, and the app stops after six of those, because the setup itself can be the reason. A monitor that goes away before the app makes the virtual display does not count. Both counts start again after a good setup. To start again, choose the preset, or disconnect the monitor for a minute and connect it again. If the monitor is away when the app stops, connect it first. If the setups fail after three of these new connections too, a new connection does not help any more. The app also tries again after a sleep of the Mac, and at the next log in if **Auto-Restore After Crash** is on. If that setting is off, the preset can stay off after a log in, also when you connect the monitor again. Choose the preset then. The menu shows **Disable HiDPI** while a saved preset is off. Choose that if the preset must not come back
- With **Auto-Apply on Reconnect** off, the app makes one setup and does not try again, also after a new connection. A sleep of the Mac gives one more setup, if the monitor is there in the first 10 seconds after the wake. The next log in does too, if the monitor is there when the app starts and **Auto-Restore After Crash** is on. If you switch **Auto-Apply on Reconnect** on while the monitor is there without its preset, disconnect the monitor for a minute and connect it again. Since 1.3.2, the preset then comes back. Since 1.3.2, a preset that waited for a game or for the end of a display sleep also gets the same number of tries as with **Auto-Apply on Reconnect** on. On the Mac mini with simulated monitors and with **Auto-Apply on Reconnect** on, the app stopped after three failed setups and after six dropouts. The next connection put the preset on. For the failed setups, I used a test build that acted as if macOS made no virtual display. I saw the other limits in a simulation of the code only
- Since 1.3.2, the app tries again when macOS makes no virtual display. That happened on my M4 Max with macOS 27.2.1, when a test build started while the display slept. The app then stayed without a preset. On the Mac mini with simulated monitors, macOS made the virtual display in the sleep, so that test did not show the fault. The preset was on right after the wake. With the test build that acted as if macOS made no virtual display, the preset was on after 24 to 27 seconds in four runs. The limits above apply here too
- The app also looks every 30 seconds. Since 1.3.2, it then checks that the monitor still shows the virtual display, and that the virtual display still has the size of the preset. A contributor wrote (#18) that the app can miss the end of the mirror when the number of displays stays the same. If macOS refuses the new mirror, or if the new mirror ends too, the app tries again at the next display changes, but not more than five times in 20 seconds. It also tries after 30 seconds, 1, 2 and 4 minutes. After that, it tries each 4 minutes. To get your windows back before that, choose **Disable HiDPI**. I did not see such an end of the mirror in normal use. On the Mac mini, a test program ended the mirror of a simulated monitor 2 times, and a test build held back the message of macOS. The app put the mirror back after 15 and 20 seconds. The first second after a new setup is different. If the mirror ends then and macOS refuses a new one for about 5 seconds, the app takes the preset off and sets the monitor to its 2.0x mode. Choose the preset again then. A game, a slide show, a display sleep or a loss of the monitor in these seconds does not take the preset off. The app then tries the mirror again as above
- With more than one display, the app saves the arrangement of the other displays and puts it back after it creates the virtual display again. It saves one arrangement for each preset size and each set of connected displays. The first time you use a preset with a set of displays, macOS places them. The app also saves which display is the main display, and puts that back too. A contributor wrote the first version of this (#15)
- I tested the arrangement on a 57" G9 with the MacBook display as the second display. It came back after a restart of the app, a preset change and a refresh rate change. A display sleep did not change it. All four tests ran on 1.3.0 test builds. 1.3.1 changed much of this code. I tested 1.3.1 on a base M6 Mac mini with simulated monitors. The app put the second display back in its place after a restart of the app, and after the monitor was away for 40 seconds. After the monitor was away for 5 seconds, or the second display for 20 seconds, macOS had put it there before the app looked. With three displays, the app put both other displays back after the restart and after the 40 seconds, and macOS did it after the 5 seconds
- The app puts the arrangement back after it sets up the preset, after the monitor returns, and after a wake of the Mac. It also does that when another display comes back, for example when you open the MacBook lid. It waits about 2 seconds each time, and 5 seconds or more after a wake. If you move a display in these first seconds, the app can move it back. Move it again then
- Two other displays with the same model and the same serial number look the same to the app. macOS places the displays then, and the app does not move them. The app also leaves the places to macOS when the saved places overlap, for example after you change the resolution of a display
- I tested 3 sleeps of the Mac on an earlier 1.3.0 test build, with the mirror. Two sleeps had the MacBook display as the second display, and one had the G9 alone. In each one the display was off for 90 to 95 seconds. The Mac slept in parts with short wakes between them. The longest part was 72 seconds in one sleep, and 27 to 38 seconds in the other two. I did not test an overnight sleep or a third display
- After each of the 3 sleeps, the app found the G9 again in 8 seconds or less, and it kept the same virtual display. The arrangement, the main display and the resolution were the same as before the sleep. In these sleeps macOS did not move a display, so the app had nothing to put back. The app also did not create the virtual display again, so the monitor check before the mirror did not run
- I unplugged the monitor cable for 35 seconds and connected it again. The app kept the saved arrangement, and the second display was in the same place after the reconnect. With **Keep External as Main Display** on, the monitor was the main display again. I tested this 1 time, on an earlier 1.3.0 test build
- On an M5 Ultra, with the G9 as the only display, the monitor disconnected 2 times in the first night with the 1.3.0 code. It was away for about 10 minutes, and then for more than 6 hours. The Mac was awake. The next night it disconnected one more time, for more than 11 hours. Each time the app put 5120x1440 at 120 Hz back by itself, about 10 seconds after the monitor returned
- During a PowerPoint slide show with a second display, PowerPoint sets the monitor to 1920x1080. The monitor returns to the preset when the show ends, and the app then puts the arrangement back. I tested this with 3 shows of a blank presentation and the MacBook display as the main display. In 1 more show, the monitor was the main display. PowerPoint then set the virtual display to 800x600, and the app set the size back in 1 second. I did not look at the monitor during these shows. They ran on earlier 1.3.0 test builds
- A second display can become a part of the mirror when the app starts, after a preset change, or after a cable reconnect. It then shows a copy of the monitor's desktop, and pink flashes can show on that copy. I saw this when macOS had the second display as a mirror of the monitor while the app was off
- To correct it, take the second display out of the mirror. I did that with a display tool. The **Use as** setting in **System Settings > Displays** is the usual way, and I did not test it. Version 1.2.7 did the same at 3 starts on my M4 Max. Before those starts, my tests changed what macOS stores for these displays
- An older version could also put the mirror on the second monitor while the first one was away. macOS remembers that, and does it again each time the first monitor goes away. 1.3.1 ends that mirror. With simulated monitors on the Mac mini, that took less than a second, and macOS did not do it at the next disconnect
- With a second external monitor, the preset stays with the monitor that you applied it to. Except for the two G9 groups, the menu group does not choose the monitor. With a 57" G9 and a 49" G9, the group does not choose between them. If no monitor is saved, the preset goes to the widest one. When the saved monitor goes away, the app waits for it and does not use the other monitor. Version 1.2.7 could put the mirror on the other monitor, or not put the preset back. To move the preset to the other monitor, disconnect the first one. Wait until the menu shows **No HiDPI active**, and then choose the preset. That takes about 20 seconds, and up to a minute after a wake
- When a G9 is connected and you choose a G9 preset or a custom scale from a G9 menu, the app puts it on the G9. Do that when the preset is on the other monitor. Since 1.3.2, when no G9 is connected, the preset goes to another connected 32:9 monitor with at least 3840 pixels in the width. Version 1.3.1 and older could save the wrong one. On the Mac mini, that occurred with 1.3.1 when another monitor was the saved one. A simulated G9 and a wider simulated television came right after the choice. In a simulation of the code, it also occurred when HiDPI was off and the G9 went away in the first seconds after the choice. On the Mac mini, a check stopped that setup before the mirror. Since 1.3.2, the app takes the G9 in the first case, and waits for it in the second one. When the G9 is the saved monitor, the app also waits if the G9 is away for a moment at the choice, and no other wide monitor is there. The app waits if **Auto-Apply on Reconnect** is on. If it is off, the app waits only when the screens sleep or an app in full screen blocks the displays just after your choice. In all other cases, and if another monitor is saved, choose the preset again when the G9 is back. While a Samsung monitor is saved and not connected, you can put a G9 preset only on another wide monitor, for example one with 3840x1200 pixels. For all other monitors, choose a preset from another group. The app corrects the monitor only when you choose a preset, not when it starts. If the preset is on another 32:9 monitor, or if that one is the saved monitor, a new choice does not move the preset. Disconnect that monitor first, as in the point above
- Of two monitors of the same model, the app uses the one with the saved serial number. If both report the same number, or if one of them or both report no number, the app cannot tell them apart. The preset can then move to the other monitor when the first one goes away. The same can occur with two models of one maker that have the same serial number. It can occur when both have the same native size, or when the app never saw the two together
- With **Auto-Restore After Crash** off, a preset can still come on at the next log in. If the monitor was disconnected before the log out, **Auto-Apply on Reconnect** brings the preset back. Since 1.3.2, it can also occur when macOS did not make the virtual display and you log out in the first seconds after a wake. I saw this in a simulation of the code only
- I tested the rules of 1.3.1 on a base M6 Mac mini with simulated monitors. The monitor with the preset was away for 40 seconds, and the other one stayed. The app made no mirror on the other monitor, and the preset was back about 4 seconds after the return. The result was the same when the app started with the other monitor alone. I also started the app with the other monitor as the saved one, and then chose the G9 preset. The preset went to the simulated G9, with HiDPI on and with HiDPI off. I also tested rules that are new in 1.3.2 there. The simulated G9 went away just after the choice of its preset, or during the setup, and the other monitor stayed. The app made no mirror on the other monitor, and the preset was back 4 to 7 seconds after the return. I also tested another model of the same maker that had the serial number of the G9. There, the preset was on, and the G9 was away for 40 seconds. The result was the same. I tested the rule for two monitors of the same model in a simulation of the code only. macOS did not accept two simulated monitors with the same product ID and serial number. I did not test two real external monitors

## Troubleshooting

**App won't open** — builds from 1.2.6 on are notarized and should open normally. If macOS 15 or later blocks an older build, go to **System Settings > Privacy & Security** after the first try, and click **Open Anyway**. On macOS 14 and earlier, right-click the app, select "Open", and confirm in the security dialog.

**Resolution doesn't apply** — after a start, the app needs about 10 seconds to put your last preset back. If nothing changes, choose the preset again. If that does not help, disable HiDPI, wait a few seconds, try again.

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

With the mirror, I found no setting that keeps 120 Hz, HiDPI text and a fractional scale together without flashes. The full results, the limits of the test and the other known issues are in [docs/pink-flashes.md](docs/pink-flashes.md).

The **Diagnostics** menu shows an estimate for your current settings.

**Picture looks soft, or lower resolution than it should** — check `/tmp/g9helper.log` for the `Panel N: native ...` line. It prints the panel's native size and which refresh rates that panel actually offers at that size. The app writes that line when it sets up a preset. After a short loss of the monitor, look for a line with `WARNING: panel` too. If the rate you want isn't listed there, the link can't carry it at full resolution: try a different port or cable, or drop the rate. To rule out the mirror, use a preset that sets the monitor to its own mode. On the 57" G9 with `native 7680x2160`, that is **3840x1080 (2.0x)**. If the log of a 57" G9 says `native 5120x1440`, its 2.0x preset still uses the mirror, so use **5120x1440 at 1x**. On another monitor, use the 2.0x preset in the menu of that monitor.

**Brightness tools can't see the monitor** — while a virtual display is active, m1ddc, MonitorControl and DisplayBuddy may not list the panel at all (`m1ddc display list` comes back empty). G9 Helper's own **Monitor Controls** menu is not affected, because it talks to the panel directly. If the Monitor Controls menu says the controls are not available, the panel did not answer on that connection. See the note under Known issues. If brightness seems to drift on its own, turn off Eco Saving Plus in the OSD. The panel's adaptive backlight moves with the screen content.

## How it works

1. Creates a virtual display with the HiDPI flag and a 2x framebuffer
2. Mirrors the virtual display to your physical monitor
3. macOS renders at 2x into the virtual framebuffer
4. The framebuffer gets scaled to your monitor's native resolution

Built with Swift (UI) and Objective-C (display management). The VirtualDisplayManager is compiled without ARC (`-fno-objc-arc`) because the private CGVirtualDisplay APIs need manual memory control.

## Uninstall

1. Menu bar icon > Settings > toggle off **Start at Login**
2. Menu bar icon > **Quit**
3. Trash the app from /Applications

## License

MIT — free software, use at your own risk. This relies on undocumented macOS APIs that Apple could change at any time.

---

Made by AL in Dallas
