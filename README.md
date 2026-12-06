<p align="center">
  <img src="Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png" alt="Slap My Mac" width="128" height="128">
</p>

<h1 align="center">Slap My Mac</h1>

<p align="center"><b>Tap your MacBook. Hear your voice.</b></p>

<p align="center">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-14%2B-lightgrey">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-orange">
  <img alt="Apple silicon" src="https://img.shields.io/badge/Apple%20silicon-motion%20sensor-blue">
  <img alt="license" src="https://img.shields.io/badge/license-MIT-blue">
  <img alt="privacy" src="https://img.shields.io/badge/network-none-brightgreen">
</p>

<p align="center">
  <a href="https://github.com/MSrajput12/SlapMyMac/releases/latest"><b>⬇️ Download the latest release</b></a>
</p>

---

Slap My Mac is a small menu bar app. Give your MacBook a gentle tap and it plays the voice you picked from your own audio library. It feels the tap with the Mac's built-in motion sensor, so loud music, talking or typing do not trigger it. If your Mac has no usable sensor, it can listen through the microphone instead.

Everything runs on your Mac. The app has no network code, no accounts and no analytics.

<!--
Add screenshots or a short demo here once you have them:
<p align="center"><img src="docs/screenshots/dashboard.png" width="720"></p>
-->

> [!NOTE]
> **Early release.** Motion sensor mode reads an **undocumented Apple interface**. It was tested on an Apple silicon MacBook Air and may not work on every Mac. A macOS update could break it. The microphone method is the fallback. See [Limitations](#limitations).

## Contents

[Installation](#installation) · [Quick start](#quick-start) · [Using the app](#using-the-app) · [How it works](#how-it-works) · [Features](#features) · [Settings](#settings) · [Permissions](#permissions) · [Privacy](#privacy) · [Limitations](#limitations) · [Building from source](#building-from-source) · [Troubleshooting](#troubleshooting) · [FAQ](#faq)

## Installation

**Requirements:** macOS 14 Sonoma or later. An Apple silicon MacBook for motion sensor mode. Any Mac with a microphone for microphone mode.

### Option 1: one command (no security warning)

Open **Terminal** and paste:

```bash
curl -fsSL https://raw.githubusercontent.com/MSrajput12/SlapMyMac/main/install.sh | bash
```

It downloads the latest release, copies **Slap My Mac** into **Applications** and opens it. You can read the short script first: [install.sh](install.sh). It only writes to `/Applications` and a temporary folder.

### Option 2: download the DMG

1. Download the `.dmg` from the [latest release](https://github.com/MSrajput12/SlapMyMac/releases/latest).
2. Open it and drag **Slap My Mac** into **Applications**.
3. Open Slap My Mac. Its icon appears in the menu bar.

### If macOS says "Apple could not verify Slap My Mac is free of malware"

The app is not notarized by Apple (that needs a paid developer account), so macOS blocks the first launch of a downloaded copy. This does not mean the app is harmful. The full source code is in this repository.

**Do not click "Move to Trash".** Click **Done**, then use one of these:

**Terminal**

```bash
xattr -dr com.apple.quarantine "/Applications/Slap My Mac.app"
open "/Applications/Slap My Mac.app"
```

**System Settings**

1. Open the app once and click **Done**.
2. Go to **System Settings → Privacy & Security**.
3. Scroll down, find the message about Slap My Mac and click **Open Anyway**.
4. Enter your password and click **Open**.

### Uninstall

1. Turn off **Launch at Login** in Settings, then quit the app from the menu bar.
2. Delete `/Applications/Slap My Mac.app`.
3. Optional, removes your library, settings and permission:

```bash
rm -rf ~/Library/Application\ Support/Slap\ My\ Mac
defaults delete com.slapmymac.SlapMyMac
tccutil reset Microphone com.slapmymac.SlapMyMac
```

## Quick start

1. Open **Detection**, keep **Motion sensor** selected and click **Enable Tap Detection**.
2. Open **Audio Library**, import audio files or a folder, then click the circle beside the one voice to use.
3. In **Detection**, run **Start Calibration**, tap the palm rest five times, then click **Apply**.
4. Close the window. The app keeps running in the menu bar. Tap the Mac to hear your voice.

> Tap gently on the body of the Mac, such as the palm rest. Never hit the screen.

## Using the app

### Menu bar

| Item | What it does |
|---|---|
| Status line and **Voice** | Shows whether detection is healthy and which voice is active |
| **Monitoring** switch, **Start / Stop Monitoring** | Turns tap detection on or off |
| **Pause / Resume Detection** | Pauses detection without turning monitoring off |
| **Set Up Tap Detection…** | Appears until detection is enabled |
| **Play Selected Voice**, **Stop Playback** | Plays or stops the active voice by hand |
| **Open Main Window**, **Dashboard**, **Audio Library**, **Settings…** | Opens the window on that screen |
| **Quit Slap My Mac** | Stops everything |

The menu bar icon is the logo with a status dot. A monochrome symbol is available in Settings.

### Main window

| Screen | What it is for |
|---|---|
| **Dashboard** | Status, detection count, last event, active voice, test trigger |
| **Audio Library** | Import, search, filter, sort, preview, rename, delete, choose the active voice |
| **Detection** | Method, sensitivity, cooldown, calibration, listening test, live meter |
| **Settings** | Launch at Login, appearance, volume, menu bar icon |
| **Diagnostics** | Hardware and service status, last error, log export |
| **About** | Version and privacy summary |

Closing the window does not stop the app.

## How it works

```mermaid
flowchart LR
    A[Motion sensor<br/>or microphone] --> B[Tap detector]
    B --> C{Checks}
    C -->|typing or clicking nearby| X[Ignored]
    C -->|still playing or cooling down| X
    C -->|lifting or carrying| X
    C -->|passes| D[Play active voice]
```

Only the method you choose runs.

| Method | How it detects a tap | Trade-off |
|---|---|---|
| **Motion sensor** (default, experimental) | Reads the built-in accelerometer (about 800 readings a second on the test Mac), removes gravity and slow tilting, and looks for a sudden jolt that fades quickly | Uses an undocumented Apple interface. Apple silicon MacBooks that have the sensor only. Sound does not trigger it |
| **Microphone** | Looks for a sudden jump above the room's noise level with a short, low-pitched decay | Other sharp noises can trigger it. Needs microphone permission |

**Sensor sensitivity** sets how hard a tap must be: about 0.25 g at 0%, 0.07 g at 50% and 0.02 g at 100%.

**Guards that apply to both methods**

- Hits within half a second of a key press or click are ignored (optional).
- Detection is muted during playback and for 0.6 s afterwards, so the voice cannot trigger itself.
- The cooldown limits how often audio can play, and a new tap never interrupts audio that is playing.
- With false-trigger reduction on, the sensor method rejects lifting and carrying, and the microphone method rejects lingering and high-pitched sounds.

### Measured on a MacBook Air (Apple silicon)

From the standalone sensor test used while building this app.

| Measurement | Result |
|---|---|
| Needs root | No |
| Sample rate | about 796 per second |
| Resting noise (strongest) | 0.003 g |
| Gentle palm-rest taps | 0.105 – 0.158 g |
| Typing and trackpad clicking | 0.026 g |

Results on other Macs will differ. Run **Calibration** on your own Mac.

## Features

- **Menu bar utility** that keeps running with the window closed
- **Unlimited local audio library:** import files, folders or drag and drop. MP3, M4A, M4B, MP4, AAC, AC3, WAV, AIFF, AIFC, CAF, FLAC, AU, SND
- **Search, filter, sort, rename, delete,** waveform and playback progress, duration and format
- **Exactly one active voice,** with a confirmation when you switch
- **Calibration:** record five normal taps and get suggested settings
- **Listening test:** see what would trigger without playing audio
- **Test trigger** that uses the same playback path as a real tap
- **Live meter** of movement or input level against your threshold
- **Reliable lifecycle:** recovers after sleep and wake, display sleep, user switching and audio device changes, with limited retries
- **Launch at Login** and **Start Monitoring Automatically** options
- **Light, dark and system** appearance
- **Diagnostics** with a log export that leaves out file names and personal paths
- **Single instance:** opening a second copy does nothing

## Settings

| Setting | Notes |
|---|---|
| Method | Motion sensor or Microphone |
| Sensitivity | 0–100%. The threshold in g is shown for the sensor |
| Cooldown | 0.3–10 s between plays |
| Trigger threshold, Mode | Microphone only. Modes: Strict, Balanced, Responsive |
| Reduce false triggers | Rejects lifting, carrying or non-tap noises |
| Ignore hits while typing or clicking | On by default |
| Pause detection while the display sleeps | Saves battery and releases the sensor or microphone |
| Playback volume | Relative to the Mac's output volume |
| Launch at Login | Uses the system login item. You may need to approve it in System Settings |
| Start Monitoring Automatically | Resume monitoring at launch |
| Open the main window at launch | Off after the first launch |
| Appearance, Menu bar icon | System, light or dark. Logo or monochrome symbol |

## Permissions

The app asks only for what the chosen method needs.

| Permission | When |
|---|---|
| Microphone | Only if you enable detection with the microphone method |
| Login item | Only if you turn on Launch at Login |

Motion sensor mode requests no permission. The app does not use Accessibility, Input Monitoring, notifications, the network or file-wide access. "Ignore hits while typing" only checks how long ago the last key press or click happened. Details: [docs/PERMISSIONS.md](docs/PERMISSIONS.md).

## Privacy

- No network code in the app.
- Sensor readings and microphone audio are analysed in memory and discarded. Nothing is recorded or uploaded.
- Imported audio is **copied** to `~/Library/Application Support/Slap My Mac`. Your original files are never changed or deleted.
- Logs contain no audio, file names or personal paths.
- When the microphone method is on, macOS shows its orange microphone indicator.

## Limitations

- The sensor interface is undocumented, so a macOS update could stop it working. There is no warning in advance.
- Only Apple silicon MacBooks with the sensor are supported for motion mode. Desktop and Intel Macs are expected to have no sensor. Other Macs are untested.
- No detection while the Mac sleeps or the lid is closed.
- Other bumps can trigger a tap and very soft taps can be missed. Using the Mac on a lap or in a moving vehicle is untested.
- The microphone method can be triggered by sharp sounds and does not work well with a Bluetooth headset as input.
- The app is signed locally and not notarized, so downloaded copies show a first-launch warning.
- No in-app input device picker, no global shortcuts and no auto-update.

More: [docs/HARDWARE_COMPATIBILITY.md](docs/HARDWARE_COMPATIBILITY.md).

## Building from source

**Prerequisites:** macOS 14 or later, Xcode 16 or later.

```bash
git clone https://github.com/MSrajput12/SlapMyMac.git
cd SlapMyMac
./build.sh --skip-tests --dmg --install
```

This builds a universal Release app, installs it to Applications and writes `dist/SlapMyMac-<version>.dmg`. Pressing Run in Xcode starts a debug copy that stops when Xcode quits, so use the command above for daily use. Details: [BUILD_INSTRUCTIONS.md](BUILD_INSTRUCTIONS.md).

Run the logic tests of the platform-independent core:

```bash
swift test
```

### Publishing a release

Push a version tag and GitHub builds the DMG on a Mac runner and publishes it:

```bash
git tag v1.2.1
git push origin v1.2.1
```

See [docs/PUBLISHING.md](docs/PUBLISHING.md).

### Project layout

```
Sources/
├─ App/          app entry, app delegate, window controller, app model
├─ Views/        SwiftUI screens and menu bar menu
├─ Models/       settings, audio item, detection settings
├─ Services/     monitoring state machine, settings, diagnostics, sleep/wake, login item
├─ Audio/        library, importer, playback engine, trigger coordinator, waveform
├─ Detection/    motion tap detector, impact detector, calibration, sensor and microphone sources
└─ Utilities/    task scheduler, system info
Resources/       assets, app icon, Info.plist, entitlements
Tests/           unit tests
scripts/         Xcode project generator, DMG builder
install.sh       one-command installer
```

## Troubleshooting

| Problem | Fix |
|---|---|
| No window or Dock icon after launch | Normal. Use the menu bar icon, or open the app again from Applications |
| Nothing happens when tapping | Check the status in the menu bar, that a voice is selected, and run Calibration |
| Sensor: "Detection could not be started" | Quit any other copy, press Retry, or switch to the microphone. Diagnostics shows the error code |
| Taps are missed | Run Calibration or raise sensitivity |
| Typing or small bumps trigger it | Lower sensitivity and keep the typing guard and false-trigger reduction on |
| Plays twice for one tap | Two copies are running. Quit one from the menu bar |
| Microphone access denied | System Settings → Privacy & Security → Microphone → enable Slap My Mac. To be asked again: `tccutil reset Microphone com.slapmymac.SlapMyMac` |
| No sound | Select a voice, check the app volume, the Mac volume and the output device, then press Sound Test |
| Launch at Login fails | Move the app to Applications and check System Settings → General → Login Items |

More: [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md). Export a log from **Diagnostics** when reporting a problem.

## FAQ

**Does it record my audio?** No. In sensor mode the microphone is not used. In microphone mode audio is analysed in memory and discarded.

**Will music or talking trigger it?** Not in sensor mode, because it feels movement, not sound. In microphone mode, loud sounds can.

**Does it work on Intel Macs or desktop Macs?** They do not have this sensor, so use the microphone method there. This is untested.

**Why does macOS warn me?** The app is not notarized. See [the fix above](#if-macos-says-apple-could-not-verify-slap-my-mac-is-free-of-malware).

**Is hitting the Mac hard a good idea?** No. A light tap is enough. Never hit the screen.

## Contributing

Bug reports, ideas and pull requests are welcome in [Issues](https://github.com/MSrajput12/SlapMyMac/issues). When reporting a problem, include your Mac model, macOS version and the Diagnostics export.

## License

[MIT](LICENSE)
