# Slap My Mac

Tap your MacBook and hear a voice of your choice. Slap My Mac is a small macOS menu bar app that feels the
tap with the Mac's built-in motion sensor (or, if you prefer, listens through the microphone) and plays one
sound from your own audio library.

## Download

Get the latest **`.dmg`** from the [Releases](../../releases) page, open it and drag **Slap My Mac** into
**Applications**.

The app is not notarised by Apple, so macOS blocks the first launch. Do one of these once:

- Right-click the app → **Open** → **Open**, or
- run `xattr -dr com.apple.quarantine "/Applications/Slap My Mac.app"` in Terminal.

Requires macOS 14 or later. It lives in the menu bar and keeps running after you close its window.

## Set up

1. Open **Detection**, keep **Motion sensor** selected and click **Enable Tap Detection**.
2. Open **Audio Library**, import audio files or a folder, and click the circle beside the one voice to use.
3. In **Detection**, run **Start Calibration**, tap the palm rest five times, then **Apply**.
4. Close the window. Tap the Mac to hear your voice.

Tap gently on the body of the Mac. Never hit the screen.

## Features

- Menu bar control: monitoring on/off, pause, resume, play voice, open window, quit
- Unlimited local library: import files or folders, drag and drop, search, filter, rename, delete, waveform preview
- Exactly one active voice, with confirmation when you switch
- Adjustable sensitivity and cooldown, calibration, live movement meter, test trigger
- Sleep/wake, display sleep and user-switch recovery
- Launch at Login, light and dark appearance
- Diagnostics screen with a privacy-safe log export

## Detection methods

| Method | How it works | Trade-off |
|---|---|---|
| Motion sensor (default, experimental) | Reads the built-in accelerometer and detects the jolt of a tap. No microphone. | Uses an **undocumented** Apple interface that a macOS update could break. Only Apple silicon MacBooks that have the sensor. |
| Microphone | Listens for the thud of a tap. | Other sharp noises can trigger it. Needs microphone permission. |

Only the method you choose runs. Other bumps can still trigger a tap and very soft taps can be missed.
More in [docs/HARDWARE_COMPATIBILITY.md](docs/HARDWARE_COMPATIBILITY.md).

## Privacy

No network code. Sensor readings and microphone audio are analysed in memory and discarded. Imported audio is
copied to `~/Library/Application Support/Slap My Mac` and never leaves your Mac.

## Build from source

Needs macOS 14+ and Xcode 16+.

```bash
git clone https://github.com/MSrajput12/SlapMyMac.git
cd SlapMyMac
./build.sh --skip-tests --dmg --install
```

This builds a universal Release app, installs it to Applications and writes `dist/SlapMyMac-<version>.dmg`.
Pressing Run in Xcode starts a debug copy that stops when Xcode quits, so use the command above for daily use.
Details: [BUILD_INSTRUCTIONS.md](BUILD_INSTRUCTIONS.md).

Pushing a tag such as `v1.2.1` makes GitHub build the DMG and publish it on Releases
([docs/PUBLISHING.md](docs/PUBLISHING.md)).

## Documentation

| Document | Contents |
|---|---|
| [BUILD_INSTRUCTIONS.md](BUILD_INSTRUCTIONS.md) | Building, testing, build errors |
| [docs/INSTALLATION.md](docs/INSTALLATION.md) | Install, update, uninstall |
| [docs/PERMISSIONS.md](docs/PERMISSIONS.md) | Microphone and login item setup |
| [docs/HARDWARE_COMPATIBILITY.md](docs/HARDWARE_COMPATIBILITY.md) | Sensor details and limits |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Common problems |
| [docs/PUBLISHING.md](docs/PUBLISHING.md) | GitHub releases and DMG |

## Project layout

```
Sources/{App, Views, Models, Services, Audio, Detection, Utilities}
Resources/{Assets.xcassets, AppIcon, Info.plist, SlapMyMac.entitlements}
Tests/SlapMyMacTests
scripts/   Xcode project generator, DMG builder
```
