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
sed 's/MIN_OS/10.5/' Legacy/Info.plist > "$app/Contents/Info.plist"
cp Icon/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp Legacy/Runtime-notice.txt "$app/Contents/Resources/"

# The 10.5 runtime predates LC_MAIN. These exact Apple sources supply the
# entry point, program variables and dyld glue missing from current i386 SDKs.
(
    cd "$csu"
    shasum -a 256 -c - <<'FILES'
98a4c0765ed0e1785a914abdd84892243d0b6f4b1295fdfb439b9349269897c6  crt.c
b5a7b2b43c057c1290359a473ed00a501af81f169968a9be7d2ea8acec1c9e93  dyld_glue.s
54f31aa7297d465159d3d8f93ca761ab6e7eb98a438fcaa0029602d73e41848a  start.s
FILES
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
"$exe" --sample
echo "Verified both Intel architectures. Only the x86_64 code ran on this host."
echo "Build directory: $work"
