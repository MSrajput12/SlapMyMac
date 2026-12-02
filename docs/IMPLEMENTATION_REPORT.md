# Implementation report — Slap My Mac 1.2.0 (1 December 2026)

## Bottom line

- Delivered: source and Xcode project. No compiled app; the build environment is Linux.
- 1.2.0 renames the app from SlapVoice and copies old settings and library on first launch.
  **The renamed project and the migration have not been compiled or run on a Mac.**
- Version 1.0.0 was built and run on the owner's MacBook Air. No feature-by-feature results were reported.
- **Versions 1.1.0 (motion sensor mode) and 1.2.0 have not been compiled or run on a Mac.**
- A standalone script confirmed the sensor on that Mac ([measurements](HARDWARE_COMPATIBILITY.md)).
  **Tap-to-play through the app's sensor mode is unverified.**

## Verification levels

| Level | What it covers | Result |
|---|---|---|
| Automated tests (Swift 6.0.3, Linux) | Models, both detectors, method switching, calibration, library, importer, playback coordination, monitoring/sleep-wake state, settings, diagnostics, scheduler | 97 tests, 0 failures, 5 consecutive runs ([list](test-results.txt)) |
| Compiler checks against hand-written stand-ins for Apple modules | App delegate, app model, window controller, playback, microphone, motion sensor, system info, waveform, login item, sleep/wake and system services | No errors. Does **not** prove the real SDK signatures match |
| Syntax parse only | All SwiftUI views, `SlapMyMacApp.swift`, `AVFoundationTests.swift` | No syntax errors |
| Project consistency script | pbxproj references, file paths, target file lists, scheme, plists, icon sizes | Consistent |
| Standalone script on the owner's Mac | Finding, waking, opening and reading the accelerometer | Worked without root |
| Not run for 1.2.0 | `xcodebuild`, `build.sh`, 4 AVFoundation tests, the app | — |

## New in 1.1.0

- Motion sensor detection, the default, with the microphone kept as a user-selectable alternative
- Streaming tap detector with false-trigger rejection, sensor calibration and live movement meter
- Only the selected method runs; the sensor method asks for no microphone permission
- Existing 1.0.0 settings are kept. If detection was enabled, it now uses the motion sensor.

## Completed features (implemented in source)

- Menu bar app with status indicator, all requested menu commands; keeps running with the window closed
- Dashboard, Audio Library, Detection, Settings, Diagnostics, About
- Import files and folders, drag and drop, search, filter, sort, preview, waveform, rename, delete
- Persistent private copies; at most one active voice, chosen by the user, confirmation on switching
- Single audio player: no overlap; pause, resume, stop, volume
- Motion sensor tap detection (opt-in, experimental): sensitivity, cooldown, still-before and settle checks
- Microphone impact detection (opt-in): sensitivity, threshold, cooldown, three modes, noise-floor tracking,
  decay and low-frequency checks
- Both: typing/click guard, playback echo guard
- Listening test, calibration, level meter, simulated impact through the real playback route
- Sleep/wake, display sleep, user switch, device change and stalled input recovery with bounded retries
- Launch at Login (`SMAppService`), start-monitoring preference, single running instance
- Diagnostics screen and redacted log export; light, dark and system appearance
- App icon and logo assets, build script, project generator, documentation

## Tested features (core logic only)

| Requirement | Tested by automated test | Still needs a Mac |
|---|---|---|
| Multiple and folder import | Yes, with a stand-in audio inspector | File pickers, drag and drop, real decoding |
| One active voice, persistence, missing or corrupt files | Yes | UI behaviour |
| No overlapping playback, cooldown, echo guard | Yes, with a fake player | Audible playback |
| On/off, pause/resume, no duplicate sessions | Yes, with a fake microphone | Real audio engine |
| Sleep/wake recovery and retries | Yes, simulated events | Real sleep and wake |
| Permission denied, granted, revoked | Yes, simulated | System prompts |
| Preferences persist | Yes, in-memory storage | `UserDefaults` across restarts |
| Detection algorithms | Yes, synthetic signals | **Real taps, typing and noise** |
| Motion sensor access in the app | No | All of it |
| Launch, background operation, Launch at Login, light/dark | No | All of it |

## Hardware-dependent features

Sensor presence and access, tap detection accuracy, all detector constants and defaults, calibration,
microphone selection, sleep/wake timing, device changes, speaker vibration and echo, battery use.
See [MANUAL_TEST_CHECKLIST.md](MANUAL_TEST_CHECKLIST.md).

## Known limitations

- The motion sensor method depends on an undocumented interface that may stop working after a macOS update.
- False and missed triggers are possible with either method.
- Reading the sensor at about 800 samples per second uses some CPU and battery; not measured in the app.
- No detection during sleep, or (by default) while the display is off.
- An active microphone shows the orange indicator and may prevent idle sleep while the display is on.
- No automatic relaunch if the app crashes or is force quit; it returns at next login if Launch at Login is on.
- Not sandboxed, not notarised, signed locally. Rebuilding may require granting permission again.
- Uses the system's default input device; there is no in-app device picker.
- Drag and drop works in the Audio Library screen.
- Sensitivity is shared by both methods, so recalibrate after switching.
- Pause/resume exists where it means something (monitoring, playback). Sleep/wake observers have start/stop;
  storage and login item managers hold no running work.
- Some formats may play without a waveform.
- If the library index is damaged it is rebuilt with generic titles.

## Choices made where the brief left room

- **Logo:** artwork pixels are unchanged. The noisy backdrop outside the rounded square in the supplied PNG
  was made transparent so the icon has clean corners. The untouched file is in `Resources/AppIcon/`.
  The menu bar shows the logo with a status dot; a monochrome symbol is optional.
- **Apple logo:** the supplied artwork contains Apple's logo. Apple restricts third-party use of it, so
  review this before distributing the app to others.
- Imported files are copied, so security-scoped bookmarks are unnecessary. Notifications are not used.
- Nothing is auto-selected; after deleting the active voice you choose another.
- Folder layout follows the brief, with documentation in `docs/`.

## Exact build instructions

```bash
unzip SlapMyMac.zip
cd SlapMyMac
./build.sh --install
```

Details: [../BUILD_INSTRUCTIONS.md](../BUILD_INSTRUCTIONS.md).
