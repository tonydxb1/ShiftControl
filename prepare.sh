#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Build
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
flags=(-target x86_64-apple-macos11 -O2 -Wall -Wextra -Werror -fstack-protector-strong -DSHIFT_STARTUP)
xcrun clang "${flags[@]}" -c App/Capability.c -o Build/Capability.o
xcrun clang "${flags[@]}" -DSHIFT_BOOT_ONLY Helper/Control.c -framework IOKit -framework CoreFoundation -o Build/ShiftRestore
/usr/bin/codesign -fs - -o runtime Build/ShiftRestore
{
    echo 'static const unsigned char restoreImage[] = {'
    /usr/bin/xxd -i < Build/ShiftRestore
    echo '};'
} > Build/BootImage.h
xcrun clang "${flags[@]}" -DSHIFT_SWITCH_ONLY Helper/Control.c -framework IOKit -framework CoreFoundation -o Build/ShiftSwitch
/usr/bin/codesign -fs - -o runtime Build/ShiftSwitch
{
    echo 'static const unsigned char switchImage[] = {'
    /usr/bin/xxd -i < Build/ShiftSwitch
    echo '};'
} > Build/SwitchImage.h
xcrun clang "${flags[@]}" -DSHIFT_SWITCH -IBuild Helper/Control.c Helper/Power.c Helper/Turbo.c -framework IOKit -framework CoreFoundation -o Build/ShiftHelper
/usr/bin/codesign -fs - -o runtime Build/ShiftHelper
digest="$(/usr/bin/openssl dgst -sha256 -r Build/ShiftHelper | cut -d' ' -f1)"
{
  printf 'let helperDigest = "%s"\n' "$digest"
  echo 'let authorizationScript = #"""'
  cat Helper/Authorize.applescript
  echo '"""#'
} > Build/Embedded.swift
