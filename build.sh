#!/bin/bash
# Sklapa Headroom.app u build/ i proverava ga na bezazlenom procesu. Ništa ne instalira.
set -euo pipefail
cd "$(dirname "$0")"
stani() { echo; echo "Greška: $1" >&2; exit 1; }

[ "$(uname)" = Darwin ] || stani "Headroom se sklapa samo na Macu."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 12 ] || stani "Potreban je macOS 12 ili noviji."
if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find clang >/dev/null 2>&1; then
  xcode-select --install 2>/dev/null || true
  echo "Nedostaju Apple-ovi alati za programere. Potvrdi instalaciju u prozoru koji se otvorio,"
  echo "pa kad završi ponovo pokreni istu komandu."
  exit 1
fi

APP="build/Headroom.app"; B="$APP/Contents"
rm -rf build; mkdir -p "$B/MacOS" "$B/Resources" build/Headroom.iconset

echo "Sklapam app..."
xcrun clang -Os -flto -fobjc-arc -mmacosx-version-min=12.0 -Wall -Wno-deprecated-declarations \
  src/core.c src/mac.c src/app.m -framework Cocoa -framework UserNotifications -Wl,-dead_strip -o "$B/MacOS/Headroom" \
  || stani "Sklapanje nije uspelo."
xcrun strip -x "$B/MacOS/Headroom"
cp src/Info.plist "$B/Info.plist"

# Ikonicu crta sama app; ako to ne uspe, app radi i bez nje.
if "$B/MacOS/Headroom" --ikona build/Headroom.iconset && iconutil -c icns build/Headroom.iconset -o "$B/Resources/Headroom.icns" 2>/dev/null; then :; else echo "  (bez ikonice u Finderu)"; fi
codesign --force --sign - "$APP" 2>/dev/null || stani "Potpisivanje nije uspelo."

echo "Proveravam na ovom Macu (na bezazlenom procesu)..."
"$B/MacOS/Headroom" --proba || stani "Provera nije prošla."
echo "Gotovo: $APP"
