#!/usr/bin/env bash
# Tests and builds "Slap My Mac.app" (universal: Apple silicon + Intel).
#
#   ./build.sh                 test, then build "dist/Slap My Mac.app"
#   ./build.sh --install       also copy it to /Applications and open it
#   ./build.sh --skip-tests    build only
#   ./build.sh --dmg           also create dist/SlapMyMac-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")"

install=false
run_tests=true
dmg=false
for argument in "$@"; do
  case "$argument" in
    --install) install=true ;;
    --dmg) dmg=true ;;
    --skip-tests) run_tests=false ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "Unknown option: $argument" >&2; exit 2 ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Slap My Mac can only be built on macOS with Xcode." >&2
  exit 1
fi
if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Full Xcode 16 or later is required (Command Line Tools alone are not enough)." >&2
  echo "Install Xcode, open it once, then run:" >&2
  echo "  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer" >&2
  exit 1
fi

mkdir -p build dist
common=(-project SlapMyMac.xcodeproj -scheme SlapMyMac -derivedDataPath build/DerivedData)

run_logged() {
  local log="$1"; shift
  if ! "$@" >"$log" 2>&1; then
    echo "Failed. Errors from $log:" >&2
    grep -E "error:|failed|FAILED" "$log" | head -40 >&2 || tail -40 "$log" >&2
    exit 1
  fi
}

if $run_tests; then
  echo "==> Running tests"
  run_logged build/test.log xcodebuild test "${common[@]}" -destination "platform=macOS"
  grep -E "Executed [0-9]+ tests" build/test.log | tail -1
fi

echo "==> Building Release"
run_logged build/release.log xcodebuild build "${common[@]}" -configuration Release \
  -destination "generic/platform=macOS" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO

product="build/DerivedData/Build/Products/Release/Slap My Mac.app"
rm -rf "dist/Slap My Mac.app" dist/SlapMyMac-app.zip
ditto "$product" "dist/Slap My Mac.app"
codesign --verify --deep --strict "dist/Slap My Mac.app"
echo "Architectures: $(lipo -archs "dist/Slap My Mac.app/Contents/MacOS/Slap My Mac")"
ditto -c -k --keepParent "dist/Slap My Mac.app" dist/SlapMyMac-app.zip
echo "Built dist/Slap My Mac.app"

if $dmg; then
  echo "==> Creating DMG"
  scripts/make_dmg.sh "dist/Slap My Mac.app" dist
fi

if $install; then
  echo "==> Installing to /Applications"
  pkill -x "Slap My Mac" 2>/dev/null || true
  sleep 1
  rm -rf "/Applications/Slap My Mac.app"
  ditto "dist/Slap My Mac.app" "/Applications/Slap My Mac.app"
  open "/Applications/Slap My Mac.app"
  echo "Installed. Look for the Slap My Mac icon in the menu bar."
fi
