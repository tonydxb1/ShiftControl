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
    *) target=10.5 ;;
esac
target=${MACOSX_DEPLOYMENT_TARGET:-$target}
case "$target" in
    10.[0-4]|10.[0-4].*) echo "The deployment target must be 10.5 or later." >&2; exit 1 ;;
esac
out="Build/legacy-$arch"
app="$out/ShiftControl Legacy.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
sed -e "s/MIN_OS/$target/" -e 's/BUILD_NUMBER/6/' Legacy/Info.plist > "$app/Contents/Info.plist"
cp Icon/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# Recent Apple linkers can emit LC_MAIN even with a pre-10.8 target.
# Prefer ld-classic where Apple provides it and check the actual load command.
compiler=${CC:-cc}
old_start=no
case "$target" in
    10.[5-7]|10.[5-7].*) old_start=yes ;;
esac
classic=$("$compiler" -print-prog-name=ld-classic 2>/dev/null || true)
compile() {
    if [ "$old_start" = yes ] && [ -x "$classic" ]; then
        set -- -Wl,-ld_classic "$@"
    fi
    "$compiler" -arch "$arch" -mmacosx-version-min="$target" -std=gnu99 -Os -Wall -Wextra \
        -Wno-deprecated-declarations -framework Cocoa -framework IOKit "$@"
}
compile Legacy/Monitor.m -o "$app/Contents/MacOS/ShiftControlLegacy"
lipo "$app/Contents/MacOS/ShiftControlLegacy" -verify_arch "$arch"
if [ "$old_start" = yes ]; then
    otool -l "$app/Contents/MacOS/ShiftControlLegacy" | awk -v target="$target" '
        $1 == "cmd" && $2 == "LC_UNIXTHREAD" { found = 1 }
        $1 == "cmd" && ($2 == "LC_MAIN" || $2 == "LC_DYLD_CHAINED_FIXUPS") { modern = 1 }
        $1 == "cmd" && $2 == "LC_DYLD_INFO_ONLY" && target ~ /^10\.5(\.|$)/ { modern = 1 }
        END { exit !(found && !modern) }
    ' || { echo "This linker did not produce a pre-10.8 executable. Try an older Xcode." >&2; exit 1; }
fi
if [ -x /usr/bin/codesign ]; then
    /usr/bin/codesign --force --sign - "$app"
    /usr/bin/codesign --verify "$app"
fi
echo "Built $app ($arch, minimum $target)"
if [ "${1:-}" = --test ]; then
    compile -Wno-unused-function Legacy/Tests.m -o "$out/Tests"
    "$out/Tests"
    compile -Wno-unused-function Legacy/MenuTests.m -o "$out/MenuTests"
    "$out/MenuTests" --limits-only
    "$app/Contents/MacOS/ShiftControlLegacy" --sample
fi
