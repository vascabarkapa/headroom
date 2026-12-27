#!/bin/bash
# Stops Headroom (everything paused is resumed) and removes it. The log stays.
set -euo pipefail
ID="local.headroom"
PLIST="$HOME/Library/LaunchAgents/$ID.plist"
DOMAIN="gui/$(id -u)"

stop_app() {
  if launchctl print "$DOMAIN/$ID" >/dev/null 2>&1; then
    launchctl bootout "$DOMAIN/$ID" 2>/dev/null || true
  fi
  pkill -TERM -u "$(id -u)" -x Headroom 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8; do pgrep -u "$(id -u)" -x Headroom >/dev/null || return 0; sleep 1; done
}

stop_app
rm -f "$PLIST"; rm -rf "$HOME/Applications/Headroom.app" "$HOME/Library/Application Support/Headroom"
defaults delete "$ID" >/dev/null 2>&1 || true
echo "Headroom was removed. The log is still at ~/Library/Logs/Headroom.log"
