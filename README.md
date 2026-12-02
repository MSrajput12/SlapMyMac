# Slap My Mac

A native macOS menu bar app that plays the voice you choose when you tap your Mac.

**Status of version 1.2.0:** version 1.0.0 was built and run on the owner's MacBook Air. Later versions add
motion sensor detection and the new name and **have not yet been compiled or run on a Mac.** A separate script confirmed that
the same MacBook Air's sensor can be read and registers gentle taps. See
[docs/IMPLEMENTATION_REPORT.md](docs/IMPLEMENTATION_REPORT.md).

Formerly named SlapVoice; see [Coming from SlapVoice](docs/INSTALLATION.md#coming-from-slapvoice).

## Download and install (no Xcode)

1. Open the DMG (from the repository's **Releases** page) and drag **Slap My Mac** into **Applications**.
2. The app is not notarised by Apple, so macOS blocks the first launch. Either right-click the app →
   **Open** → **Open**, or run: `xattr -dr com.apple.quarantine "/Applications/Slap My Mac.app"`
3. Open it from Applications. It lives in the menu bar and keeps running without Xcode.

## Make the DMG yourself

On a Mac with Xcode: `./build.sh --skip-tests --dmg` creates `dist/SlapMyMac-<version>.dmg`.
Without Xcode: push this folder to GitHub, then push a tag (`git tag v1.2.0 && git push origin v1.2.0`).
GitHub builds the DMG and publishes it on Releases. See [docs/PUBLISHING.md](docs/PUBLISHING.md).

## Quick start

Needs macOS 14 or later and Xcode 16 or later.

```bash
cd SlapMyMac
./build.sh --install
```

Or open `SlapMyMac.xcodeproj`, choose the **SlapMyMac** scheme and **My Mac**, and press **Run** (⌘R).

Then, in the app:

1. Keep **Motion sensor** selected and click **Enable Tap Detection**. (The microphone is the alternative.)
2. **Audio Library** → import audio → click the circle beside one voice.
3. **Detection** → **Start Calibration** → tap the palm rest five times → **Apply**.
4. Close the window. Slap My Mac keeps running in the menu bar.

Tap gently on the body of the Mac. Never hit the screen.

## How detection works

Two methods; you choose one, and only that one runs.

| Method | How | Trade-off |
|---|---|---|
| Motion sensor (default, experimental) | Feels the jolt of a tap with the built-in accelerometer. No microphone. | Uses an **undocumented** Apple interface that a macOS update could break. Apple silicon MacBooks that have the sensor only. |
| Microphone | Listens for the thud of a tap using public APIs. | Other sharp noises can trigger it. Needs microphone permission. |

Either way, other bumps can trigger it and very soft taps can be missed.
Details: [docs/HARDWARE_COMPATIBILITY.md](docs/HARDWARE_COMPATIBILITY.md).

## Features

- Menu bar control: on/off, start, stop, pause, resume, play voice, open window, quit
- Unlimited library: multiple files, folders, drag and drop, search, filter, sort, rename, delete, waveform
- One active voice, chosen by you, with confirmation when switching
- Sensitivity, cooldown, listening test, calibration, simulated test trigger (threshold and three modes for the microphone)
- Sleep/wake, display sleep, user switching and audio device change recovery
- Launch at Login (`SMAppService`), light and dark appearance
- Diagnostics screen and privacy-safe log export

## Privacy

No network code. Sensor readings and microphone audio are analysed in memory and discarded. Imported files are copied to
`~/Library/Application Support/Slap My Mac`.

## Documents

| Document | Contents |
|---|---|
| [BUILD_INSTRUCTIONS.md](BUILD_INSTRUCTIONS.md) | Building, testing, build errors |
| [docs/PUBLISHING.md](docs/PUBLISHING.md) | GitHub, releases, DMG |
| [docs/INSTALLATION.md](docs/INSTALLATION.md) | Install, update, uninstall |
| [docs/PERMISSIONS.md](docs/PERMISSIONS.md) | Microphone and login item setup |
| [docs/HARDWARE_COMPATIBILITY.md](docs/HARDWARE_COMPATIBILITY.md) | Sensor investigation and limits |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Common problems |
| [docs/MANUAL_TEST_CHECKLIST.md](docs/MANUAL_TEST_CHECKLIST.md) | What to verify on your Mac |
| [docs/IMPLEMENTATION_REPORT.md](docs/IMPLEMENTATION_REPORT.md) | Completed, tested and untested |

## Layout

```
Sources/{App, Views, Models, Services, Audio, Detection, Utilities}
Resources/{Assets.xcassets, AppIcon, Info.plist, SlapMyMac.entitlements}
Tests/SlapMyMacTests
scripts/   project and icon generators
```
