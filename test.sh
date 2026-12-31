#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./prepare.sh
python3 Tests/fixtures.py
fixtures=()
while IFS= read -r path; do fixtures+=("$path"); done < Build/models.list
flags=(-IBuild -std=gnu11 -Wall -Wextra -Werror -O2)
xcrun clang "${flags[@]}" Tests/PlatformTests.c -framework CoreFoundation -framework IOKit -o Build/PlatformTests
Build/PlatformTests
xcrun clang "${flags[@]}" Tests/StartupTests.c -o Build/StartupTests
Build/StartupTests
xcrun clang "${flags[@]}" Tests/SwitchInstallTests.c -o Build/SwitchInstallTests
Build/SwitchInstallTests
xcrun clang "${flags[@]}" -DSTARTUP_FIXTURE -DSHIFT_STARTUP -DSHIFT_SWITCH_ONLY Tests/TransactionTests.c -framework IOKit -framework CoreFoundation -o Build/SwitchTests
for fixture in "${fixtures[@]}"; do Build/SwitchTests "$fixture"; done
xcrun clang "${flags[@]}" -DSTARTUP_FIXTURE -DSHIFT_STARTUP -DSHIFT_BOOT_ONLY Tests/TransactionTests.c -framework IOKit -framework CoreFoundation -o Build/BootTests
xcrun clang "${flags[@]}" -DSTARTUP_FIXTURE -DSHIFT_STARTUP Tests/TransactionTests.c -framework IOKit -framework CoreFoundation -o Build/SaveTests
for fixture in "${fixtures[@]}"; do Build/BootTests "$fixture"; Build/SaveTests "$fixture"; done
xcrun clang -std=gnu11 -Wall -Wextra -Werror -O2 Tests/PowerTests.c -o Build/PowerTests
Build/PowerTests
xcrun clang "${flags[@]}" Tests/TurboTests.c -framework CoreFoundation -framework IOKit -o Build/TurboTests
Build/TurboTests
xcrun swiftc -target x86_64-apple-macos11 -module-cache-path Build/modules App/History.swift App/Frequency.swift App/CPUTemperature.swift Tests/HistoryTests.swift -o Build/HistoryTests
Build/HistoryTests
xcrun clang -target x86_64-apple-macos11 -Wall -Wextra -Werror -c Tests/FakeCapability.c -o Build/FakeCapability.o
engine=(-import-objc-header App/Capability.h Build/FakeCapability.o App/Presets.swift App/PowerPresets.swift App/Engine.swift)
xcrun swiftc -target x86_64-apple-macos11 -module-cache-path Build/modules Tests/PresetTests.swift "${engine[@]}" Build/Embedded.swift -o Build/PresetTests
Build/PresetTests
xcrun swiftc -target x86_64-apple-macos11 -module-cache-path Build/modules Tests/PowerPresetTests.swift "${engine[@]}" Build/Embedded.swift -o Build/PowerPresetTests
Build/PowerPresetTests
xcrun clang -Wall -Wextra -Werror -O2 Tests/PolicyTests.c -framework CoreFoundation -o Build/PolicyTests
xcrun clang -std=gnu11 -Wall -Wextra -Werror -O2 Tests/TransactionTests.c -framework IOKit -framework CoreFoundation -o Build/TransactionTests
Build/PolicyTests "${fixtures[@]}"
for fixture in "${fixtures[@]}"; do Build/TransactionTests "$fixture"; done
if [[ "${1:-}" = "--transport" ]]; then
    # This test removes elevation entirely and runs a fake helper as the current user.
    mkdir -p Build/Transport/{MacOS,Helpers}
    fake=Build/Transport/Helpers/ShiftHelper
    xcrun clang Tests/FakeHelper.c -o "$fake"
    hash="$(/usr/bin/openssl dgst -sha256 -r "$fake" | cut -d' ' -f1)"
    sed -e "1c\\
let helperDigest = \"$hash\"" -e 's/ with prompt promptText with administrator privileges//' Build/Embedded.swift > Build/Transport.swift
    if grep -q 'administrator privileges' Build/Transport.swift; then exit 1; fi
    xcrun swiftc -target x86_64-apple-macos11 -D TEST_TRANSPORT -module-cache-path Build/modules Tests/EngineTests.swift "${engine[@]}" Build/Transport.swift -o Build/Transport/MacOS/Tests
    Build/Transport/MacOS/Tests
else
    xcrun swiftc -target x86_64-apple-macos11 -module-cache-path Build/modules Tests/EngineTests.swift "${engine[@]}" Build/Embedded.swift -o Build/EngineTests
    Build/EngineTests
fi
