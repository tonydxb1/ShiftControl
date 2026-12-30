#!/bin/bash
# Optional cross-build with Apple's legacy symbol stubs and unmodified Csu.
# No downloads. All compiler and linker inputs are local.
set -euo pipefail
export LC_ALL=C
if [[ $# != 2 ]]; then
    echo "Usage: $0 /path/to/MacOSX10.5.sdk /path/to/Csu-88" >&2
    exit 2
fi
sdk=$(cd "$1" && pwd -P)
csu=$(cd "$2" && pwd -P)
cd "$(dirname "$0")/.."
mkdir -p Build
work=$(mktemp -d Build/IntelLegacy.XXXXXXXX)
app="$work/ShiftControl Legacy.app"
exe="$app/Contents/MacOS/ShiftControlLegacy"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
sed -e 's/MIN_OS/10.5/' -e 's/BUILD_NUMBER/6/' Legacy/Info.plist > "$app/Contents/Info.plist"
cp Icon/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp Legacy/Runtime-notice.txt "$app/Contents/Resources/"

# Build from the same unmodified source files shipped beside the app.
mkdir "$work/Apple-Csu-88"
cp "$csu"/{crt.c,start.s,dyld_glue.s} "$work/Apple-Csu-88/"
csu="$PWD/$work/Apple-Csu-88"
manifest="$PWD/Legacy/Csu-88.sha256"
(
    cd "$csu"
    shasum -a 256 -c "$manifest"
)
frameworks="$sdk/System/Library/Frameworks"
interfaces=(
    "$frameworks/AppKit.framework/Versions/C/AppKit"
    "$frameworks/Foundation.framework/Versions/C/Foundation"
    "$frameworks/CoreFoundation.framework/Versions/A/CoreFoundation"
    "$frameworks/IOKit.framework/Versions/A/IOKit"
    "$sdk/usr/lib/libobjc.A.dylib" "$sdk/usr/lib/libSystem.B.dylib"
)
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
for arch in i386 x86_64; do
    cpu=yonah
    if [[ $arch == x86_64 ]]; then cpu=core2; fi
    cc=(xcrun clang -arch "$arch" -march="$cpu" -mmacosx-version-min=10.5 -Os -c)
    "${cc[@]}" "$csu/crt.c" -o "$work/crt-$arch.o"
    for src in start dyld_glue; do
        "${cc[@]}" -x assembler-with-cpp -DCRT=1 "$csu/$src.s" -o "$work/$src-$arch.o"
    done
    for target in Monitor Tests MenuTests; do
        "${cc[@]}" -std=gnu99 -Wall -Wextra -Werror -Wno-unused-function -Wno-deprecated-declarations \
            -Wunguarded-availability -fno-objc-arc "Legacy/$target.m" -o "$work/$target-$arch.o"
        xcrun ld-classic -arch "$arch" -platform_version macos 10.5 10.5 -syslibroot "$sdk" \
            -o "$work/$target-$arch" "$work/$target-$arch.o" "$work"/{start,crt,dyld_glue}-"$arch.o" \
            "${interfaces[@]}"
    done
done
xcrun lipo -create "$work"/Monitor-{i386,x86_64} -output "$exe"
codesign --force --sign - --digest-algorithm=sha1,sha256 "$app"
codesign --verify --all-architectures --deep --strict "$app"
python3 -B Legacy/VerifyIntel.py "$exe" "$sdk"
"$work/Tests-x86_64"
"$work/MenuTests-x86_64" --limits-only
"$exe" --sample
echo "Verified both Intel architectures. Only the x86_64 code ran on this host."
echo "Build directory: $work"
