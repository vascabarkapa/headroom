#!/bin/bash
# Sklapa Headroom, instalira ga u ~/Applications i pali ga sada i pri svakom prijavljivanju.
# Ništa se ne preuzima sa interneta i ne traži se lozinka.
set -euo pipefail
cd "$(dirname "$0")"
APP="$HOME/Applications/Headroom.app"
ID="local.headroom"
PLIST="$HOME/Library/LaunchAgents/$ID.plist"
DOMAIN="gui/$(id -u)"

stani() { echo; echo "Greška: $1" >&2; exit 1; }
zaustavi() {
  if launchctl print "$DOMAIN/$ID" >/dev/null 2>&1; then
    launchctl bootout "$DOMAIN/$ID" 2>/dev/null || true
  fi
  pkill -TERM -u "$(id -u)" -x Headroom 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8; do pgrep -u "$(id -u)" -x Headroom >/dev/null || return 0; sleep 1; done
}

[ "$(id -u)" != 0 ] || stani "Pokreni bez sudo."
./build.sh

# Ranija verzija se zvala Čuvar. Ako postoji, gasi se (i vraća sve u normalu) i uklanja.
if [ -d "$HOME/Applications/Cuvar.app" ] || [ -f "$HOME/Library/LaunchAgents/local.cuvar.plist" ]; then
  launchctl bootout "$DOMAIN/local.cuvar" 2>/dev/null || true
  pkill -TERM -u "$(id -u)" -x Cuvar 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8; do pgrep -u "$(id -u)" -x Cuvar >/dev/null || break; sleep 1; done
  rm -f "$HOME/Library/LaunchAgents/local.cuvar.plist"; rm -rf "$HOME/Applications/Cuvar.app" "$HOME/Library/Application Support/Cuvar"
  echo "Stara verzija (Čuvar) je uklonjena."
fi

echo "Instaliram..."
zaustavi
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
launchctl bootstrap "$DOMAIN" "$PLIST" || stani "App je sklopljena u $APP, ali automatsko pokretanje nije uspelo."
sleep 2
pgrep -u "$(id -u)" -x Headroom >/dev/null || stani "Headroom se nije pokrenuo. Pogledaj ~/Library/Logs/Headroom.log"
echo
PID="$(pgrep -u "$(id -u)" -x Headroom | head -1)"
echo "Na disku: $(du -sk "$APP" | cut -f1) KB. RAM: $(( $(ps -o rss= -p "$PID") / 1024 )) MB."
echo "Gotovo. Prsten u menu baru je Headroom i odmah radi sam: usporava i pauzira teške testove kad RAM zagusti."
echo "Ništa ne gasi bez tebe. Ako hoćeš da samo posmatra: klik na prsten, pa Settings (Podešavanja)."
