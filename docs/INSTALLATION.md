# Installation

## Install

`./build.sh --install`, or run `./build.sh` and drag `dist/Slap My Mac.app` into **Applications**.

Install into Applications before enabling Launch at Login.

## First launch

The main window opens once. Later launches are silent: click the menu bar icon, or open the app again
from Finder or Spotlight. (Settings → "Open the main window at launch" changes this.)

## Coming from SlapVoice

The app was renamed. macOS treats it as a new app.

1. In SlapVoice, turn off Launch at Login, then quit it.
2. Open Slap My Mac. On first launch it copies your SlapVoice library and settings.
3. Turn Launch at Login on again if you want it. The microphone method asks for permission again.
4. After checking your voices are there, you may delete the old app and
   `~/Library/Application Support/SlapVoice` (nothing there is removed automatically).

## Update

Quit the running Slap My Mac from its menu bar icon first (a second copy closes itself), then run `./build.sh --install` again. Library and settings are kept. With local signing,
macOS may ask for microphone access again and Launch at Login may need to be switched off and on.

## Uninstall

1. Turn off Launch at Login in Slap My Mac, then quit.
2. Delete `/Applications/Slap My Mac.app`.
3. Optional, removes your imported copies, settings and permission:

```bash
rm -rf ~/Library/Application\ Support/Slap\ My\ Mac
defaults delete com.slapmymac.SlapMyMac
tccutil reset Microphone com.slapmymac.SlapMyMac
```
