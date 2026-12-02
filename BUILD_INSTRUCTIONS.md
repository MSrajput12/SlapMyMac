# Build instructions

## Requirements

- macOS 14 Sonoma or later
- Full **Xcode 16 or later** (Command Line Tools alone are not enough)
- No third-party dependencies, no Apple Developer account

First time with Xcode: open it once, accept the licence, then run

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

## One command

```bash
./build.sh                # tests + universal Release build -> "dist/Slap My Mac.app"
./build.sh --install      # the same, then copy to /Applications and launch
./build.sh --skip-tests   # build only
```

If macOS says "permission denied", run `bash build.sh`.
Logs are written to `build/test.log` and `build/release.log`.

## In Xcode

1. Open `SlapMyMac.xcodeproj`.
2. Scheme **Slap My Mac**, destination **My Mac**.
3. ⌘U runs the tests. ⌘R runs the app (look in the menu bar; there is no Dock icon).

The project signs with **Sign to Run Locally**. To use your own team, select the target →
Signing & Capabilities. A stable team signature stops macOS asking for microphone access again after rebuilds.

## If the first build fails

The app target has not been compiled on a Mac yet, so an SDK-specific error is possible. Run

```bash
grep -n "error:" build/release.log build/test.log
```

and send those lines (or a screenshot of Xcode's Issue navigator) to whoever maintains the code.

## Command-line core tests

The platform-independent logic is also a Swift package:

```bash
swift test
```

This covers the core only. The four AVFoundation tests run through Xcode or `./build.sh`.

## Maintenance

- After adding or removing source files: `python3 scripts/generate_xcodeproj.py`
  (and update `Package.swift` if the file is platform-specific).
- To regenerate icons from the logo: `python3 scripts/make_assets.py` (needs Pillow).

## Optional: build on GitHub

`.github/workflows/build.yml` builds on a GitHub-hosted Mac if you push this folder to a repository,
and uploads `SlapMyMac-app.zip`. It has not been run. A downloaded app is quarantined and not notarised:
after the first blocked launch use System Settings → Privacy & Security → **Open Anyway**.
