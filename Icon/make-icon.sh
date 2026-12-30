#!/bin/bash
# Run with the macOS SDK and Xcode or the Command Line Tools installed.
set -euo pipefail
cd "$(dirname "$0")"
cache="$(mktemp -d "$PWD/.render-XXXXXXXX")"
trap 'rm -rf "$cache"' EXIT
xcrun swiftc -module-cache-path "$cache/modules" DrawIcon.swift -o "$cache/render"
"$cache/render" "$cache/AppIcon.iconset"
iconutil -c icns -o AppIcon.icns "$cache/AppIcon.iconset"
cp "$cache/AppIcon.iconset/icon_512x512.png" Preview.png
