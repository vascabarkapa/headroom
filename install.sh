#!/bin/bash
# Builds Headroom, installs it in ~/Applications and starts it now and at every login.
# Nothing is downloaded from the internet and no password is needed.
set -euo pipefail
cd "$(dirname "$0")"
APP="$HOME/Applications/Headroom.app"
ID="local.headroom"
PLIST="$HOME/Library/LaunchAgents/$ID.plist"
DOMAIN="gui/$(id -u)"

die() { echo; echo "Error: $1" >&2; exit 1; }
stop_app() {
  if launchctl print "$DOMAIN/$ID" >/dev/null 2>&1; then
    launchctl bootout "$DOMAIN/$ID" 2>/dev/null || true
  fi
  pkill -TERM -u "$(id -u)" -x Headroom 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8; do pgrep -u "$(id -u)" -x Headroom >/dev/null || return 0; sleep 1; done
}

[ "$(id -u)" != 0 ] || die "Run without sudo."
./build.sh

# An earlier version was named Cuvar. If present, it is stopped (which puts everything back to normal) and removed.
if [ -d "$HOME/Applications/Cuvar.app" ] || [ -f "$HOME/Library/LaunchAgents/local.cuvar.plist" ]; then
  launchctl bootout "$DOMAIN/local.cuvar" 2>/dev/null || true
  pkill -TERM -u "$(id -u)" -x Cuvar 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8; do pgrep -u "$(id -u)" -x Cuvar >/dev/null || break; sleep 1; done
  rm -f "$HOME/Library/LaunchAgents/local.cuvar.plist"; rm -rf "$HOME/Applications/Cuvar.app" "$HOME/Library/Application Support/Cuvar"
  echo "The old version (Cuvar) was removed."
fi

echo "Installing..."
stop_app
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
rm -rf "$HOME/Applications/Headroom.app"
cp -R build/Headroom.app "$APP"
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
PID="$(pgrep -u "$(id -u)" -x Headroom | head -1)"
echo "On disk: $(du -sk "$APP" | cut -f1) KB. RAM: $(( $(ps -o rss= -p "$PID") / 1024 )) MB."
echo "Done. The ring in the menu bar is Headroom, and it already works on its own: it slows and pauses heavy processes started by AI agents when RAM gets tight."
echo "It never quits anything without you. If you only want it to observe: click the ring, then Settings."
