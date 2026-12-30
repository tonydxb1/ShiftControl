#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
arch=${ARCH:-$(uname -m)}
case "$arch" in
    i386|x86_64) ;;
    *) echo "Use an Intel Mac and its matching Xcode toolchain." >&2; exit 1 ;;
esac
host=$(sw_vers -productVersion | cut -d. -f1,2)
case "$host" in
    10.[0-4]) echo "This monitor requires Mac OS X 10.5 or later." >&2; exit 1 ;;
    10.5) target=10.5 ;;
    *) target=10.6 ;;
esac
target=${MACOSX_DEPLOYMENT_TARGET:-$target}
out="Build/legacy-$arch"
app="$out/ShiftControl Legacy.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
sed "s/MIN_OS/$target/" Legacy/Info.plist > "$app/Contents/Info.plist"
cp Icon/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
compile() {
    "${CC:-cc}" -arch "$arch" -mmacosx-version-min="$target" -std=gnu99 -Os -Wall -Wextra \
        -Wno-deprecated-declarations -framework Cocoa -framework IOKit "$@"
}
compile Legacy/Monitor.m -o "$app/Contents/MacOS/ShiftControlLegacy"
if [ -x /usr/bin/codesign ]; then
    /usr/bin/codesign --force --sign - "$app"
    /usr/bin/codesign --verify "$app"
fi
echo "Built $app ($arch, minimum $target)"
if [ "${1:-}" = --test ]; then
    compile -Wno-unused-function Legacy/Tests.m -o "$out/Tests"
    "$out/Tests"
    "$app/Contents/MacOS/ShiftControlLegacy" --sample
fi
