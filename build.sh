#!/bin/bash
# Builds Headroom.app into build/ and checks it on a harmless process. Installs nothing.
set -euo pipefail
cd "$(dirname "$0")"
die() { echo; echo "Error: $1" >&2; exit 1; }

[ "$(uname)" = Darwin ] || die "Headroom can only be built on a Mac."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 12 ] || die "macOS 12 or later is required."
if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find clang >/dev/null 2>&1; then
  xcode-select --install 2>/dev/null || true
  echo "Apple's developer tools are missing. Confirm the installation in the window that opened,"
  echo "then run the same command again when it finishes."
  exit 1
fi

APP="build/Headroom.app"; B="$APP/Contents"
rm -rf build; mkdir -p "$B/MacOS" "$B/Resources" build/Headroom.iconset

echo "Building the app..."
xcrun clang -arch arm64 -arch x86_64 -Oz -flto -fobjc-arc -mmacosx-version-min=12.0 -Wall -Wno-deprecated-declarations \
  src/core.c src/agents.c src/mac.c src/app.m -framework Cocoa -framework UserNotifications -Wl,-dead_strip,-no_function_starts,-no_data_const -o "$B/MacOS/Headroom" \
  || die "Build failed."
xcrun strip -x "$B/MacOS/Headroom"
cp src/Info.plist "$B/Info.plist"

# The app draws its own icon; if that fails, it still works without one.
if "$B/MacOS/Headroom" --icons build/Headroom.iconset && iconutil -c icns build/Headroom.iconset -o "$B/Resources/Headroom.icns" 2>/dev/null; then :; else echo "  (no icon in Finder)"; fi
codesign --force --sign - "$APP" 2>/dev/null || die "Signing failed."

echo "Checking on this Mac (using a harmless process)..."
"$B/MacOS/Headroom" --self-test || die "The check failed."
echo "Done: $APP"
