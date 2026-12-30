# ShiftControl Legacy

This standalone menu bar monitor is intended for Intel MacBook Pros that cannot run the SwiftUI app, including the 32-bit Core Duo generation. It uses Cocoa and IOKit and runs as an ordinary user. It never writes CPU preferences, installs services or calls the ShiftControl helper.

## Classic for Leopard and Snow Leopard

**ShiftControl Classic.app** is an experimental, unsigned menu bar monitor for the earliest Intel MacBook Pros, including the 2006 Core Duo. Extract the Classic ZIP on the Mac and double-click the app. No compiler is needed. It uses [Apple’s system Python](https://www.bx.psu.edu/~nate/doc/macosx_python_matrix.html) and the [PyObjC Cocoa bridge](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/RubyPythonCocoa/Articles/RubyPythonMacOSX.html) included with [OS X 10.5 and 10.6](https://stackoverflow.com/questions/1653153/install-pyobjc-on-python-2-6-on-os-x-10-5).

Click the CPU percentage to see the Mac and CPU model, temperature when available and power source. CPU load and temperature update every two seconds. Power refreshes every 20 seconds and after a gap in CPU sampling. Classic has no EPP or frequency reading. Quit from the menu. Tiger 10.4 is outside this target.

To reproduce the bundle from source, run `./Legacy/build-classic.sh` from the repository root. For a terminal-only sample on Leopard or Snow Leopard, run `/usr/bin/python -E Legacy/Classic.py --sample`. Newer Macs without Apple's Python 2 and PyObjC should use the native build.

**Classic verification** covered the packaged script's terminal sample using Python 2.5.6, 2.7.18 and 3.9 on 64-bit Intel Ventura, including live CPU load, model, TCXC temperature and power source. The 2.5.6 test invoked a locally compiled interpreter with system libffi and a Darwin platform setting that skips an obsolete Gestalt check. It ran the bundled executable with `-E` and `--sample`. A Python 3 simulation exercised the menu entry point, timer, changing CPU ticks, battery transitions, read-only SMC requests, fallback to a proximity sensor and the Quit action wiring with 32-bit and 64-bit data sizes. The ZIP preserved the executable permission. A real 32-bit Mac, Apple's original Python and PyObjC, and launching on 10.5 or 10.6 remain unverified.

Run `python3 -B Legacy/ClassicTests.py` on a development machine to test the menu logic without AppKit or hardware access. To also verify the bundle’s executable path, permissions and contents, run `python3 -B Legacy/ClassicTests.py "Build/legacy-classic/ShiftControl Classic.app"`. These tests use simulated Cocoa and system APIs.

## Build and run the native Legacy app

Use an Intel Mac with Xcode and its command-line tools for that OS. From the repository root, run `./Legacy/build.sh`, then open the app at the path printed by the script. Click the **CPU** percentage to see readings or quit. The app samples every two seconds.

```sh
./Legacy/build.sh
./Legacy/test.sh
```

The test command rebuilds, runs synthetic checks, then prints a one-second sample without starting the menu. To sample again on a 64-bit build, run `"Build/legacy-x86_64/ShiftControl Legacy.app/Contents/MacOS/ShiftControlLegacy" --sample`.

The script selects the architecture reported by `uname -m`. On a Core Duo use `ARCH=i386 ./Legacy/build.sh` with an Xcode release that includes 32-bit Intel libraries. The result is in `Build/legacy-i386/`. Build 4 targets Mac OS X 10.5 by default. The 64-bit bundle requires a Core 2 or later. Use Classic on a Core Duo without a working 32-bit compiler.

The two [Intel CPU targets](https://clang.llvm.org/doxygen/Driver_2ToolChains_2Arch_2X86_8cpp_source.html) are Yonah for 32-bit Core Duo and Core 2 for 64-bit Macs. The compiler checks reject SSE4 or AVX on both and SSSE3 on 32-bit builds. For targets before 10.8, the build also checks that the executable has the [older launch command](https://embeddedartistry.com/blog/2019/05/20/exploring-startup-implementations-os-x/) required by those systems.

## Interpreting the menu

- CPU load is the overall busy fraction between two Mach CPU tick samples. The power source comes from the internal battery's [IOKit description](https://developer.apple.com/documentation/iokit/1523867-iopsgetpowersourcedescription).
- The EPP line checks [Intel CPUID leaf 6, EAX bits 7 and 10](https://cdrdv2-public.intel.com/874240/325462-090-sdm-vol-1-2abcd-3abcd-4.pdf#page=462). It shows hardware capability only. The monitor cannot report or change the current policy.
- Temperature uses read-only AppleSMC requests for two-byte `sp78` readings. The menu names the [sensor](https://github.com/acidanthera/VirtualSMC/blob/master/Docs/iStat.txt) used. Both monitors try package and die sensors first, then the hottest valid core sensor (including `TC0C` and `TC1C`), then proximity. A periodic rescan can recover a preferred sensor after it becomes available. **CPU proximity** (`TC0P`) measures near the CPU and can be cooler than the die.
- Active speed requires a 64-bit build and a reference clock. Legacy matches IOReport’s ACNT/MCNT or APERF/MPERF counters by thread ID and shows an active-time weighted mean over complete pairs. It checks the full CPU group if the MSR subgroup has no usable pairs. It retries discovery every 30 seconds if the driver starts late or a subscription stops returning counters. Conflicting readings or a change in reporting threads interrupt the estimate until two consistent samples arrive. The GHz printed in a CPU model name is a specification. Missing sensors or invalid samples show as unavailable.

## Native verification

The 64-bit app was built and ad-hoc signed with Xcode 15.2 on a MacBookPro16,1 running Ventura 13.7.8 (22H730), with a 10.5 deployment target. The package check requires a 10.5 minimum version and the legacy LC_UNIXTHREAD entry point. Signature verification, synthetic tests and the terminal sample passed. An ordinary, unsandboxed terminal sample reported CPU load, model, EPP capability, battery power, TCXC temperature and active speed. In the restricted test sandbox, the two optional sensors correctly displayed as unavailable.

Both the monitor and test suite compiled to i386 object files targeting 10.5 with the modern SDK. The available SDK cannot link a 32-bit app. Older SDKs, actual 32-bit execution, menu interactions, sleep and earlier Mac models remain unverified.
