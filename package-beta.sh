#!/bin/bash
# Package the three locally built apps. No upload, install or network requests.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
mkdir -p Build
work="$(mktemp -d Build/IntelBeta.XXXXXXXX)"
main=ShiftControl-1.9-beta-17-Intel
legacy=ShiftControl-Legacy-6-Intel64
native="Build/legacy-x86_64/ShiftControl Legacy.app"
bits="64-bit Intel"
archs=(x86_64)
if [[ $# != 0 ]]; then
    if [[ $# != 2 || "$1" != --universal ]]; then
        echo "Usage: $0 [--universal Build/IntelLegacy.XXXXXXXX]" >&2
        exit 2
    fi
    native="$2/ShiftControl Legacy.app"
    legacy=ShiftControl-Legacy-6-Intel
    bits="32-bit and 64-bit Intel"
    archs=(i386 x86_64)
    cmp Legacy/Runtime-notice.txt "$native/Contents/Resources/Runtime-notice.txt"
fi
classic=ShiftControl-Classic-5-CoreDuo
for name in "$main" "$legacy" "$classic"; do
    mkdir "$work/$name"
    cp LICENSE "$work/$name/LICENSE.txt"
done
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Build/ShiftControl.app/Contents/Info.plist)" = "1.9"
test "$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$native/Contents/Info.plist")" = "10.5"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Build/ShiftControl.app/Contents/Info.plist)" = "17"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$native/Contents/Info.plist")" = 6
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' 'Build/legacy-classic/ShiftControl Classic.app/Contents/Info.plist')" = 5
cmp Legacy/Classic.py 'Build/legacy-classic/ShiftControl Classic.app/Contents/MacOS/ShiftControlClassic'
exe="$native/Contents/MacOS/ShiftControlLegacy"
lipo "$exe" -verify_arch "${archs[@]}"
for arch in "${archs[@]}"; do
    otool -arch "$arch" -l "$exe" | awk '
    $1 == "cmd" && $2 == "LC_UNIXTHREAD" { found = 1 }
    $1 == "cmd" && ($2 == "LC_MAIN" || $2 == "LC_DYLD_INFO_ONLY" || $2 == "LC_DYLD_CHAINED_FIXUPS") { modern = 1 }
    $1 == "version" && $2 == "10.5" { leopard = 1 }
    END { exit !(found && leopard && !modern) }
' || { echo "Rebuild the $arch slice of ShiftControl Legacy"; exit 1; }
done
ditto --noextattr --norsrc Build/ShiftControl.app "$work/$main/ShiftControl.app"
ditto --noextattr --norsrc "$native" "$work/$legacy/ShiftControl Legacy.app"
if [[ "${#archs[@]}" == 2 ]]; then
    cp Legacy/Runtime-notice.txt "$work/$legacy/"
    runtime="$work/$legacy/Apple-Csu-88"
    mkdir "$runtime"
    cp "$2"/Apple-Csu-88/{crt.c,start.s,dyld_glue.s} "$runtime/"
    cp Legacy/Licenses/APSL-{1.1,2.0}.txt Legacy/Csu-88.sha256 "$runtime/"
    (cd "$runtime"; shasum -a 256 -c Csu-88.sha256)
fi
ditto --noextattr --norsrc "Build/legacy-classic/ShiftControl Classic.app" "$work/$classic/ShiftControl Classic.app"
cp "Tests/Check Compatibility.command" "$work/$main/"
cat > "$work/$main/Read Me.txt" <<'MAIN'
SHIFTCONTROL 1.9 BETA  •  BUILD 17  •  INTEL MACBOOK PRO  •  macOS 11 OR LATER

First, open Check Compatibility.command beside the app. It prints a local
report without an administrator prompt. Nothing is changed or uploaded.
If the Terminal window closes, open Terminal in this folder and run

    ./ShiftControl.app/Contents/MacOS/ShiftControl --compatibility

The Apple profile line shows the factory values stored on disk. A live
override of 0 means macOS reports no override. A value from 1 to 255
pauses EPP changes and appears in the menu and dashboard. On wake,
a previous EPP reading clears until the app or Auto Switch verifies it.
No background service is required to see live sensors.

Disable Turbo Boost is available from the dashboard and menu bar on
eligible Macs. Turn it on to cap the CPU at its base frequency on both
battery and AC. Turn it off to restore the normal limit. Changes require
administrator approval. A restart clears the cap. EPP and Low Power Mode
stay independent. Hover over the control if it is unavailable.

If macOS is overriding EPP and the dashboard offers Inspect workload table,
you can view the eight underlying values with administrator approval. This
optional check is read-only. The override can mask those settings. Please
record the override separately from the table in any feedback.

The main app is locally signed and has no Apple notarization. macOS may
block it. Keep security protections enabled. Only use builds you trust.

Quit any running copy before opening this beta. Keep the original app.
The two versions share preferences and system services. Leave automatic
switching and boot restore alone during a read-only test.

Open ShiftControl.app. On candidate hardware, Read EPP asks for administrator
approval and checks the live macOS CPU policy. If it fails, stop and save
the displayed reason. Other controls can change power settings or install
services. No change is necessary to report compatibility.

The earlier build 12 passed a live write and restore on one hardware
configuration, an i9-9880H MacBookPro16,1 on Ventura 13.7.8 build 22H730.
Build 17 EPP writes have been simulated. Its Turbo Boost cap and restore
were tested on that i9. Older CPUs without hardware EPP can monitor load
and available sensors.

The new boot helper allows time for the CPU service to finish loading.
Opening this app does not replace an installed helper. A successful
compatibility report alone cannot verify EPP, reboot or wake behavior.

For feedback, review the printed report and note what happened when you
opened the app. Omit serial numbers, full system reports and passwords.
MAIN
cat > "$work/$legacy/Read Me.txt" <<LEGACY
SHIFTCONTROL LEGACY  •  BUILD 6  •  $bits  •  MAC OS X 10.5 OR LATER

Open ShiftControl Legacy.app. Click the CPU percentage in the menu bar
to see power and available CPU readings, or to quit. This experimental
monitor cannot change EPP or install services. No Python or Xcode is required.
A proximity reading measures the area near the CPU. Missing counters or
sensors appear as unavailable. Frequency needs 64-bit mode and compatible
IOReport counters. CPU load, power and temperature work independently.
When available, CPU speed limit shows the percentage ceiling reported by
macOS. It is separate from active GHz and CPU load. A hidden limit means
the system provided no usable reading. After wake, check that temperature
updates and the power source matches the charger.

The app is locally signed and has no Apple notarization. It has been sampled
on 64-bit Ventura. Its deployment target is 10.5. Earlier OS versions and
32-bit execution need real-world testing. Keep Mac security protections
enabled. To print a local sample in Terminal, run

    "./ShiftControl Legacy.app/Contents/MacOS/ShiftControlLegacy" --sample
LEGACY
if [[ "${#archs[@]}" == 2 ]]; then
    cat >> "$work/$legacy/Read Me.txt" <<'NOTICE'

The Apple-Csu-88 folder contains the complete unmodified Apple startup
source used by this app and both Apple Public Source Licenses. See
Runtime-notice.txt for file attribution. The matching source archive
includes the build script at Legacy/build-universal.sh.
NOTICE
fi
cat > "$work/$classic/Read Me.txt" <<'CLASSIC'
SHIFTCONTROL CLASSIC  •  BUILD 5  •  EARLY INTEL MACS  •  MAC OS X 10.5 AND 10.6

Open ShiftControl Classic.app. Click the CPU percentage in the menu bar
for processor details, temperature when available, power source and Quit.
No EPP controls, frequency reading, administrator access or services.

This unsigned experimental app uses the system Python 2 and PyObjC that
shipped with Leopard and Snow Leopard. It includes no Python runtime.
The sample logic ran under Python 2.5.6 and 2.7.18 on Intel Ventura.
The original Python 2 menu and a real 32-bit Mac remain untested.
To print a sample in Terminal, run

    "./ShiftControl Classic.app/Contents/MacOS/ShiftControlClassic" --sample
CLASSIC
for name in "$main" "$legacy" "$classic"; do
    cat >> "$work/$name/Read Me.txt" <<'FEEDBACK'

Include your build number in the title of your public test report.
Review all text before sharing. Omit serial numbers and personal details.
https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml
FEEDBACK
done
mkdir "$work/verified"
for name in "$main" "$legacy" "$classic"; do
    ditto -c -k --norsrc --noextattr --keepParent "$work/$name" "$work/$name.zip"
    ditto -x -k "$work/$name.zip" "$work/verified"
    diff -qr "$work/$name" "$work/verified/$name"
done
cd "$work"
codesign --verify --deep --strict "verified/$main/ShiftControl.app"
dependencies="$(otool -L "verified/$main/ShiftControl.app/Contents/MacOS/ShiftControl")"
if [[ "$dependencies" == *libIOReport* ]]; then
    echo "The CPU sensor library must be optional on launch." >&2
    exit 1
fi
codesign --verify --all-architectures --deep --strict "verified/$legacy/ShiftControl Legacy.app"
test -x "verified/$main/Check Compatibility.command"
test -x "verified/$classic/ShiftControl Classic.app/Contents/MacOS/ShiftControlClassic"
shasum -a 256 ./*.zip > SHA256SUMS
shasum -a 256 -c SHA256SUMS
printf 'Verified test packages in %s\n' "$work"
