# Installation

## Install

`./build.sh --install`, or run `./build.sh` and drag `dist/Slap My Mac.app` into **Applications**.

Install into Applications before enabling Launch at Login.

## First launch

The main window opens once. Later launches are silent: click the menu bar icon, or open the app again
from Finder or Spotlight. (Settings → "Open the main window at launch" changes this.)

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
