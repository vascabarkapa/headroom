#!/bin/bash
# Builds build/Headroom.dmg, the file attached to each GitHub release.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
rm -rf build/dmg; mkdir build/dmg
cp -R build/Headroom.app build/dmg/
ln -s /Applications build/dmg/Applications
hdiutil create -quiet -ov -volname Headroom -srcfolder build/dmg -fs HFS+ -format ULMO build/Headroom.dmg
rm -rf build/dmg
echo "Done: build/Headroom.dmg"
