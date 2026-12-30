#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./prepare.sh
app="Build/ShiftControl.app"
flags=(-O -whole-module-optimization)
if [[ "${1:-}" == "--snapshots" ]]; then
    app="Build/Preview.app"
    flags=(-Onone -D SNAPSHOT Tests/Snapshots.swift Tests/PresetUI.swift Tests/MenuUI.swift)
fi
mkdir -p "$app/Contents/"{MacOS,Helpers,Resources}
cp Info.plist "$app/Contents/Info.plist"
if [[ "${1:-}" == "--snapshots" ]]; then
    /usr/bin/plutil -replace CFBundleIdentifier -string local.shiftcontrol.intel.preview "$app/Contents/Info.plist"
fi
cp Build/ShiftHelper "$app/Contents/Helpers/ShiftHelper"
cp Icon/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
xcrun swiftc -target x86_64-apple-macos11 -import-objc-header App/Capability.h Build/Capability.o -module-cache-path Build/modules -lIOReport -warnings-as-errors "${flags[@]}" App/*.swift Build/Embedded.swift -o "$app/Contents/MacOS/ShiftControl"
/usr/bin/codesign --force --sign - --options runtime "$app"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$app"
echo "Built $app"
