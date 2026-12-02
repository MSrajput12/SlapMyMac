#!/usr/bin/env bash
# Usage: scripts/make_dmg.sh "path/to/Slap My Mac.app" output-directory
# Creates SlapMyMac-<version>.dmg with the app and an Applications shortcut.
set -euo pipefail
app="$1"; out="$2"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
dmg="$out/SlapMyMac-$version.dmg"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Slap My Mac.app"
ln -s /Applications "$stage/Applications"
rm -f "$dmg"
hdiutil create -volname "Slap My Mac" -srcfolder "$stage" -ov -format UDZO "$dmg" >/dev/null
hdiutil verify "$dmg" >/dev/null
echo "Created $dmg"
