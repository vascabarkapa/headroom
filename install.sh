#!/bin/bash
# Installs Headroom in ~/Applications and starts it now and at every login. No password is needed.
# Run from a copy of the project, it builds the app from source. Run on its own, it downloads the latest release:
#   curl -fsSL https://raw.githubusercontent.com/vascabarkapa/headroom/main/install.sh | bash
set -euo pipefail
URL="${HEADROOM_URL:-https://github.com/vascabarkapa/headroom/releases/latest/download/Headroom.dmg}"
APP="$HOME/Applications/Headroom.app"
ID="local.headroom"
PLIST="$HOME/Library/LaunchAgents/$ID.plist"
DOMAIN="gui/$(id -u)"
TMP=""

die() { echo; echo "Error: $1" >&2; exit 1; }
cleanup() {
  [ -n "$TMP" ] || return 0
  hdiutil detach -quiet "$TMP/mnt" 2>/dev/null || true
  rm -rf "$TMP"
}
stop_app() {
  if launchctl print "$DOMAIN/$ID" >/dev/null 2>&1; then
    launchctl bootout "$DOMAIN/$ID" 2>/dev/null || true
  fi
  pkill -TERM -u "$(id -u)" -x Headroom 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8; do pgrep -u "$(id -u)" -x Headroom >/dev/null || return 0; sleep 1; done
}

# Everything runs from main, so a download that breaks off halfway does nothing.
main() {
  [ "$(uname)" = Darwin ] || die "Headroom only works on a Mac."
  [ "$(id -u)" != 0 ] || die "Run without sudo."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 12 ] || die "macOS 12 or later is required."

  local self="${BASH_SOURCE[0]:-}" new
  if [ -f "$self" ] && [ -f "$(dirname "$self")/src/app.m" ]; then
    cd "$(dirname "$self")"
    ./build.sh
    new="$PWD/build/Headroom.app"
  else
    TMP="$(mktemp -d)"; trap cleanup EXIT
    echo "Downloading Headroom..."
    curl -fsSL "$URL" -o "$TMP/Headroom.dmg" || die "The download failed. Check your internet connection and try again."
    mkdir "$TMP/mnt"
    hdiutil attach -quiet -nobrowse -readonly -mountpoint "$TMP/mnt" "$TMP/Headroom.dmg" || die "The downloaded file could not be opened."
    new="$TMP/mnt/Headroom.app"
  fi
  codesign --verify --strict "$new" 2>/dev/null || die "The app is damaged. Nothing was installed."

  echo "Installing..."
  stop_app
  mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
  rm -rf "$APP"
  cp -R "$new" "$APP"
  cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$ID</string>
<key>ProgramArguments</key><array><string>$APP/Contents/MacOS/Headroom</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
<key>ProcessType</key><string>Interactive</string>
</dict></plist>
PL
  launchctl bootstrap "$DOMAIN" "$PLIST" || die "The app was installed at $APP, but setting up automatic start failed."
  sleep 2
  pgrep -u "$(id -u)" -x Headroom >/dev/null || die "Headroom did not start. See ~/Library/Logs/Headroom.log"
  echo
  echo "Done. The ring in the menu bar is Headroom, and it already works on its own: it slows and pauses heavy processes started by AI agents when RAM gets tight."
  echo "It never quits anything without you. If you only want it to observe: click the ring, then Settings."
}
main "$@"
