# Pink flashes with G9 Helper: what to expect

This page tells you what the pink flashes are, when they occur, and which settings stop them. I measured the flashes with a camera pointed at a Samsung Odyssey Neo G9 57" (7680x2160, 120 Hz). Most tests ran on November 22, 2026 with G9 Helper 1.2.7. The stream section at the end has later tests.

## Short version

- The flashes come from the mirror that macOS uses to show a virtual display on your monitor. They are not a cable fault and not a monitor fault.
- They appear when a translucent system panel animates. Spotlight is the usual trigger.
- The monitor's own modes never showed a flash in my tests. G9 Helper now offers two of them in the menu.
- 60 Hz removed most of the flashes on the base M5 and the base M6, but not all of them on the base M5. On the M4 Max with a busy GPU, one run at 60 Hz still showed 11 flashes.
- I found no setting that keeps 120 Hz, HiDPI text and a fractional scale together without flashes. Only Apple can fix the mirror.

## What you see

A pink or magenta block, bar or thin line shows for one or two frames. It sits on or near the thing that moves: the Spotlight panel, the edge of a window, the Dock, or the menu bar. Screenshots and screen recordings do not show it. You can only see it on the monitor itself.

## When it occurs

G9 Helper makes a virtual display that is larger than your monitor. It then asks macOS to mirror that display to the monitor. macOS scales each frame down to the panel. I think the panel shows a pink area when macOS does not finish a frame in time. That is my reading of the numbers, not something I can see directly.

I counted late frames on each Mac. In most tests the flashes went up and down with the late frames. The monitor's own modes had almost no late frames and no flashes. The match was not exact: some runs had many late frames and no flashes.

Two things raise the number of late frames:

1. A panel that animates with a blur effect, such as Spotlight.
2. A busy GPU, such as a game, a 3D application or a video export.

## What I measured

Each cell is the number of flashes in one test run. A run opens and closes Spotlight ten times with an animated web page on the screen. "Spotlight only" means the GPU had no other work. "GPU load" means a second program held the GPU at 100%.

### 5120x1440 preset (1.5x) at 120 Hz

| Mac | Spotlight only | Spotlight with GPU load |
|-----|----------------|-------------------------|
| MacBook Air, base M5 | 6 | 13 |
| Mac mini, base M6 | 0 | 13 |
| MacBook Pro, M4 Max | 0 | 0 (2 thin lines when the load started) |

The M4 Max result needs a note. With the GPU at 100% this Mac delivered only about 20 new frames each second at this preset, so there were few chances for a flash. Do not read the 0 as "safe".

An earlier session on the same Mac, on November 19, did show flashes at this preset. The GPU was at 100% there too. Four runs with an animated page or the normal desktop showed 6 to 13 flashes. Runs with a still picture or a simple animation showed none.

### 4389x1234 preset (1.75x) at 120 Hz

| Mac | Spotlight only | Spotlight with GPU load |
|-----|----------------|-------------------------|
| MacBook Air, base M5 | 5 | 13 to 15 |
| Mac mini, base M6 | 0 | 5 |
| MacBook Pro, M4 Max | 0 | 8 |

A smaller preset did not help. Do not change to a smaller preset to get rid of the flashes.

### 5120x1440 preset at 60 Hz

| Mac | Spotlight only | Spotlight with GPU load |
|-----|----------------|-------------------------|
| MacBook Air, base M5 | 3 (thin lines) | 0 |
| Mac mini, base M6 | 0 | 0 |
| MacBook Pro, M4 Max | 0 | 0 |

In the session of November 19, one run on the M4 Max at 60 Hz with the GPU at 100% showed 11 flashes. Do not read the 0 for that Mac as "safe" either.

### The monitor's own modes (no virtual display)

| Mode | Base M5 | Base M6 | M4 Max |
|------|---------|---------|--------|
| 3840x1080 HiDPI at 120 Hz | 0 | 0 | 0 |
| 5120x1440 at 1x, 120 Hz | 0 | 0 | 0 |

These modes had no flashes with or without GPU load.

### Limits of these numbers

- Each number comes from one run. A second run can give a different count. Read the table as "none", "a few" or "many".
- The camera recorded 30 frames each second at 1280x720. A very small or very short flash can go undetected. I looked at every detection and counted only the ones that show pink.
- Spotlight was the only trigger in the test. Other blurred panels can behave differently.
- All three Macs used the same USB-C to DisplayPort cable.
- The MacBook Air ran macOS 27.0.1. The other two Macs ran macOS 27.2.1.
- The Spotlight panel was not the same on the three Macs. I did not make sure that it was the same panel. It had a different shape and position on two of the Macs, and Siri and Apple Intelligence settings can change it. The difference between Macs can come from the panel, from the chip, or from both. A comparison of two settings on one Mac does not have this problem.

## What to do

Choose the row that fits how you work. All of these are in the G9 Helper menu.

| You want | Use | Cost |
|----------|-----|------|
| No flashes, large sharp text | **3840x1080 (2.0x)** | Less desktop space |
| No flashes, 5120x1440 of space | **5120x1440 at 1x** | Text is not HiDPI. The Mac scales the picture to the panel, so it looks softer |
| 5120x1440 HiDPI, fewer flashes | A fractional preset with **Settings > Refresh Rate > 60 Hz** | 60 Hz. The base M5 still showed a few thin lines. The M4 Max with a busy GPU still showed flashes in one run |
| 5120x1440 HiDPI at 120 Hz | A fractional preset at 120 Hz | Flashes when Spotlight opens, more often with a busy GPU |
| 5120x1440 HiDPI without the mirror | A fractional preset with **Settings > Stream in Place of Mirror (Experimental)** | Much more GPU time, fewer than 120 updates each second, Screen Recording permission. See below |

The two "no flashes" choices do not use a virtual display. G9 Helper sets the monitor to one of its own modes and then does nothing more. macOS remembers the mode. For **3840x1080 (2.0x)**, this is true only when the line `Panel` in `/tmp/g9helper.log` says `native 7680x2160`. With a smaller native size, that preset still uses the mirror.

## What does not help

- **A different cable.** The link was the same when the flashes appeared and when they did not. Earlier versions of the README blamed the cable. That was wrong.
- **A smaller fractional preset.** See the 4389x1234 table.
- **Other virtual display tools.** Users of other tools that mirror a HiDPI virtual display report the same flashes.
- **A faster Mac, by itself.** The M4 Max had no flashes with Spotlight alone. It had flashes at some presets when the GPU was busy.

I did not test these settings: Reduce Transparency, Reduce Motion, HDR off, a different color profile, and Adaptive Sync off. I found no report that they help.

## Other known issues

- **The 2.0x preset did not hold on the base M5 and the base M6 I tested (1.2.7 and earlier).** The app reported success. A second later the desktop was at 7680x2160 with very small text. Version 1.3 sets the monitor to its own 3840x1080 HiDPI mode for this preset, which needs no mirror. I tested that change on both Macs, and the mode held. The code does the same for the 2.0x presets of the other supported monitors, if the monitor offers that mode. I did not test this on those monitors. The separate command-line tool still mirrors this preset.
- **The 2.0x preset as a mirror was not free of flashes.** On the M4 Max, where the mirror did hold, I counted 8 flashes with GPU load. The monitor's own mode replaces it for that reason too.
- **A busy GPU slows the mirror on the M4 Max.** With the GPU at 100% the 5120x1440 preset delivered about 20 new frames each second in place of 120. The base M5 and base M6 delivered 60 to 105 in the same test. The monitor's own modes stayed above 99.
- **A restart loop with Adaptive Sync off (1.2.7 and earlier).** The app read a healthy mirror as a disconnect and restarted. A contributor fixed this in version 1.3 (issue #20). The contributor tested the fix on a base M4 with 1.2.7. I did not test version 1.3 with Adaptive Sync off.
- **Variable refresh is not available with a preset.** The app drives the panel at a fixed rate while a virtual display is active.

## Why the app cannot fix the flashes at 120 Hz

A Mac cannot drive this panel at 5120x1440 HiDPI by itself. The only way I know to get that desktop is a larger virtual display that macOS mirrors and scales down. The flashes occur inside that macOS step. The app has no control over it.

I looked for another route. The virtual display interface that the app uses has no option for a fractional scale. Display override files and EDID changes do not lift the limit on recent Macs.

## Stream in place of the mirror (experimental, new in 1.3)

Version 1.3 has a setting that shows the virtual display on the monitor without the macOS mirror: **Settings > Stream in Place of Mirror (Experimental)**. It is off by default and needs macOS 14 or later. The app captures the virtual display and shows the picture in a window that covers the monitor.

What I measured on a base M6 Mac mini, with the same camera position for both:

| | Mirror | Stream |
|---|---|---|
| Largest flash in the camera frame, Spotlight with GPU load | 6573 px | 422 px |
| Pink detections outside the two areas where the test itself makes marks | 17 | 0 |
| Delay from app to panel, still desktop | Baseline | 1 to 9 ms more |

The small marks that remain with the stream are at the edge of a moving test window. They are in the mirror run too.

I ran the same camera test on an M4 Max with an earlier 1.3.0 test build on December 21, 2026. The mirror and the stream had three runs each. No run showed a flash, so that session does not compare the flashes. It does show the cost of the stream on that Mac. An animated test page was on the screen in each run. Each column has two runs at 4389x1234 and one run at 5120x1440, and the delay is from the 5120x1440 preset:

| | Mirror | Stream |
|---|---|---|
| Updates each second, test page | 120 | 84 to 88 |
| Updates each second, test page and a moving window | 120 | 105 to 107 |
| GPU busy, test page | 18 to 22% | 72 to 74% |
| GPU busy, test page and a moving window | 19 to 23% | 75 to 80% |
| Delay from app to panel, one run each | Baseline | 1 to 9 ms more |

The costs are real:

- **GPU time.** In an earlier test on the base M6 Mac mini, a stream used 87 to 90% of the GPU while a page moved. The mirror used 15%.
- **Updates.** About 80 to 108 each second in place of 120.
- **Heavy GPU load on an M4 Max.** With a prototype of the stream, the delay went to more than 200 ms with the GPU at 100%. I did not repeat that test with the setting in the app. Do not use it for games.
- **Permission.** macOS asks for Screen Recording and shows its recording indicator.

If the permission is missing, or the stream cannot start, or it stops, the app uses the mirror. With a second display connected, the stream did not start in 4 tests, and the app used the mirror. The display of a MacBook with the lid open is a second display too. The stream stops when the displays sleep. After the wake, the app uses the mirror with the same virtual display. The stream also stops when another app sets the mode of the monitor, which a PowerPoint slide show does. When the app is on the mirror, apply the preset again to start the stream again.

I did not test HDR or protected video with the stream. The flash numbers come from one Mac.

I plan to send these measurements to Apple.

## How to report what you see

Open an issue and include:

- Your Mac model and chip, and the macOS version.
- The preset and the refresh rate.
- What was on the screen when the flash occurred.
- The line with `Monitor:` from `/tmp/g9helper.log`.

A phone video of the monitor helps. A screen recording does not show the flashes.
