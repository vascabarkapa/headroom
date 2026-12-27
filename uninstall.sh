#!/bin/bash
# Gasi Headroom (sve pauzirano se nastavlja) i uklanja ga. Dnevnik ostaje.
set -euo pipefail
ID="local.headroom"
PLIST="$HOME/Library/LaunchAgents/$ID.plist"
DOMAIN="gui/$(id -u)"

zaustavi() {
  if launchctl print "$DOMAIN/$ID" >/dev/null 2>&1; then
    launchctl bootout "$DOMAIN/$ID" 2>/dev/null || true
  fi
  pkill -TERM -u "$(id -u)" -x Headroom 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8; do pgrep -u "$(id -u)" -x Headroom >/dev/null || return 0; sleep 1; done
}

zaustavi
rm -f "$PLIST"; rm -rf "$HOME/Applications/Headroom.app" "$HOME/Library/Application Support/Headroom"
defaults delete "$ID" >/dev/null 2>&1 || true
echo "Headroom je uklonjen. Dnevnik je ostao u ~/Library/Logs/Headroom.log"
