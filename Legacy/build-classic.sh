#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
app="Build/legacy-classic/ShiftControl Classic.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
sed -e 's/ShiftControl Legacy/ShiftControl Classic/' \
    -e 's/ShiftControlLegacy/ShiftControlClassic/' \
    -e 's/shiftcontrol.intel.legacy/shiftcontrol.intel.classic/' \
    -e 's/BUILD_NUMBER/5/' \
    -e 's/MIN_OS/10.5/' Legacy/Info.plist > "$app/Contents/Info.plist"
cp Icon/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp Legacy/Classic.py "$app/Contents/MacOS/ShiftControlClassic"
chmod +x "$app/Contents/MacOS/ShiftControlClassic"
plutil -lint "$app/Contents/Info.plist"
echo "Built $app for Intel OS X with system Python and PyObjC"
/usr/bin/ditto -c -k --keepParent "$app" Build/legacy-classic/ShiftControl-Classic.zip
