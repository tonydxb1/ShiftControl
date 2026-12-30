# ShiftControl Legacy

**Legacy** is a native menu bar monitor for Intel MacBook Pros running Mac OS X 10.5 or later. The combined Intel ZIP includes both i386 and x86_64 in one executable. The Mac selects the architecture at launch. It uses Cocoa and IOKit, needs no Python or developer tools and runs as an ordinary user. It never writes CPU preferences, installs services or calls the ShiftControl helper.

**Build 6 is a local development build.** The public downloads below are build 5. Build 6 retries known temperature sensors on every sample, even if the first value was invalid. It shows a separate CPU speed limit if macOS publishes one.

Extract the ZIP, open **ShiftControl Legacy.app** and click the CPU percentage. The first reading takes about two seconds. A Core Duo can show CPU load, power and available temperature readings. The GHz display requires the 64-bit executable and compatible counters. On Leopard and Snow Leopard, **Classic** offers a second way to try the monitor if Legacy fails to launch.

[Download Legacy 5 for 32-bit and 64-bit Intel](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Legacy-5-Intel.zip) · [Classic 5 for 10.5–10.6](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Classic-5-CoreDuo.zip)

The Legacy ZIP includes Apple’s original Csu-88 startup sources and both Apple Public Source Licenses in the **Apple-Csu-88** folder. Please include the build number, Mac identifier, system version and any error in a [compatibility report](https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml).

## Classic for Leopard and Snow Leopard

**ShiftControl Classic.app** is an experimental, unsigned menu bar monitor for the earliest Intel MacBook Pros, including the 2006 Core Duo. Extract the Classic ZIP on the Mac and double-click the app. No compiler is needed. It uses [Apple’s system Python](https://www.bx.psu.edu/~nate/doc/macosx_python_matrix.html) and the [PyObjC Cocoa bridge](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/RubyPythonCocoa/Articles/RubyPythonMacOSX.html) included with [OS X 10.5 and 10.6](https://stackoverflow.com/questions/1653153/install-pyobjc-on-python-2-6-on-os-x-10-5).

Click the CPU percentage to see the Mac and CPU model, temperature when available and power source. CPU load and temperature normally update every two seconds. Build 5 reads power through IOKit every 20 seconds and on the next timer tick after wake, even if a CPU sample fails. It uses the individual battery descriptions when the system lacks the newer power source API. Classic has no EPP or frequency reading. Quit from the menu. Tiger 10.4 is outside this target.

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

The single-architecture script selects the architecture reported by `uname -m`. On a Core Duo use `ARCH=i386 ./Legacy/build.sh` with an Xcode release that includes 32-bit Intel libraries. The result is in `Build/legacy-i386/`. The default deployment target is Mac OS X 10.5. The 64-bit executable requires a Core 2 or later.

The two [Intel CPU targets](https://clang.llvm.org/doxygen/Driver_2ToolChains_2Arch_2X86_8cpp_source.html) are Yonah for 32-bit Core Duo and Core 2 for 64-bit Macs. The compiler checks reject SSE4 or AVX on both and SSSE3 on 32-bit builds. For targets before 10.8, the build also checks that the executable has the [older launch command](https://embeddedartistry.com/blog/2019/05/20/exploring-startup-implementations-os-x/) required by those systems.

## Build both Intel architectures on Ventura

The optional cross-build uses Xcode 15.2 on Intel, Python 3, the link stubs from a local Mac OS X 10.5 SDK and the original [Apple Csu-88 sources](https://github.com/apple-oss-distributions/Csu/tree/Csu-88). The current SDK supplies headers. The older SDK supplies only symbol and dependency information. The build checks the three Apple startup files against fixed SHA-256 digests, compiles them unchanged and includes a [runtime notice](Runtime-notice.txt). The scripts have no download or installation step.

```sh
./Legacy/build-universal.sh /path/to/MacOSX10.5.sdk /path/to/Csu-88
```

The script prints the build directory. Use that directory in place of `Build/IntelLegacy.XXXXXXXX` below. The first command briefly adds a menu item for the AppKit test on a 64-bit Mac. The second packages the combined app, the main beta and Classic after all three have been built.

```sh
Build/IntelLegacy.XXXXXXXX/MenuTests-x86_64
./package-beta.sh --universal Build/IntelLegacy.XXXXXXXX
```

The combined build also produces `Tests-i386` and `MenuTests-i386` for a 32-bit-capable test system. The native menu test directly invokes the wake handler. It does not put the computer to sleep or post a system notification.

## Interpreting the menu

- CPU load is the overall busy fraction between two Mach CPU tick samples. The power source comes from the internal battery's [IOKit description](https://developer.apple.com/documentation/iokit/1523867-iopsgetpowersourcedescription).
- The EPP line checks [Intel CPUID leaf 6, EAX bits 7 and 10](https://cdrdv2-public.intel.com/874240/325462-090-sdm-vol-1-2abcd-3abcd-4.pdf#page=462). It shows hardware capability only. The monitor cannot report or change the current policy.
- **CPU speed limit** is the [maximum speed percentage](https://github.com/apple-oss-distributions/xnu/blob/main/iokit/IOKit/pwr_mgt/IOPM.h) currently reported by macOS. A limit of 100% can appear even when the CPU is idle. Check **Active speed** for the measured GHz. If the [IOKit function or its value](https://github.com/apple-oss-distributions/IOKitUser/blob/main/pwr_mgt.subproj/IOPMLib.h) is unavailable, the row is hidden. Leopard can still use the remaining readings.
- Temperature uses read-only AppleSMC requests for two-byte `sp78` readings. The menu names the [sensor](https://github.com/acidanthera/VirtualSMC/blob/master/Docs/iStat.txt) used. Both monitors try package and die sensors first, then the hottest valid core sensor (including `TC0C` and `TC1C`), then proximity. A periodic rescan can recover a preferred sensor after it becomes available. **CPU proximity** (`TC0P`) measures near the CPU and can be cooler than the die.
- Active speed requires a 64-bit build and a reference clock. Legacy matches IOReport’s ACNT/MCNT or APERF/MPERF counters by thread ID and shows an active-time weighted mean over complete pairs. It checks the full CPU group if the MSR subgroup has no usable pairs. It retries discovery every 30 seconds if the driver starts late or a subscription stops returning counters. Conflicting readings or a change in reporting threads interrupt the estimate until two consistent samples arrive. The GHz printed in a CPU model name is a specification. Missing sensors or invalid samples show as unavailable.

After three failed temperature probes both monitors wait 30 seconds before trying again. A wake clears the delay. The other readings continue to update while the temperature sensor is unavailable.

## Native verification

Both Intel executables linked against [archived Leopard SDK stubs](https://github.com/phracker/MacOSX-SDKs/tree/041600eda65c6a668f66cb7d56b7d1da3e8bcc93/MacOSX10.5.sdk). The script checked the entry point, CPU subtype and all 56 i386 and 60 x86_64 imports against their respective libraries. The extracted app passed signature checks for both architectures. No SDK files are bundled.

The 64-bit tests ran on a MacBookPro16,1 with Ventura 13.7.8 (22H730). The sample reported CPU load, model, EPP capability, adapter power, TCXC temperature and active speed. The CPU speed limit was 100%, matching `pmset -g therm`. The AppKit test exercised the status item, timer, readings, simulated wake and Quit wiring. Simulated limits covered all 101 integers, errors and invalid data. The optional limit disappeared when the test stopped supplying a value and returned with the new value.

### Optional 32-bit test on a newer Mac

The development test uses Python 3 and Unicorn 2.1.4 in a separate test environment. Neither is included in the app. From the project root, substitute the build directory printed by the combined build script.

```sh
python3 -B Legacy/CoreDuoTests.py "Build/IntelLegacy.XXXXXXXX/ShiftControl Legacy.app/Contents/MacOS/ShiftControlLegacy"
```

The test executes the app's actual i386 sampling, refresh and wake methods in a Core Duo emulator. It supplies simulated Objective-C, Mach and IOKit calls, including a missing power limit API. It checks CPU load, AC and battery power, unavailable readings, proximity fallback, sensor recovery and the first samples after wake. In build 5 a core initially reporting an invalid value was skipped even after it recovered. In build 6 the second sample picked up that core at 76°C instead of continuing to show 58°C.

Ventura cannot run the 32-bit app natively. The emulator does not start macOS, load AppKit or access physical sensors. Real Core Duo launch, Leopard and Snow Leopard menus, physical sleep and charger changes on those systems remain unverified.
