<p align="center">
  <img src="Icon/Preview.png" width="100" alt="ShiftControl app icon">
</p>

<h1 align="center">ShiftControl</h1>

<p align="center">Set Intel Speed Shift preferences from the macOS menu bar.</p>

<p align="center">
  <a href="https://github.com/tonydxb1/ShiftControl/releases/tag/v1.9-beta"><strong>Download 1.9 beta · build 17</strong></a> ·
  <a href="https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml">Report a test result</a> ·
  <a href="docs/guide.md">User guide</a>
</p>

## Intel MacBook Pro compatibility beta

| macOS on your Intel MacBook Pro | Download one ZIP | First test |
| --- | --- | --- |
| **11 Big Sur or newer** | [**ShiftControl 1.9 beta · build 17**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-1.9-beta-17-Intel.zip) | Run **Check Compatibility.command**. Then try the dashboard and menu bar. |
| **10.5 Leopard through 10.15 Catalina** | [**Legacy · build 6**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Legacy-6-Intel.zip) | Open the native monitor and click the CPU percentage. The same app covers 32-bit Core Duo and 64-bit Intel. |
| **10.5 or 10.6 only, if Legacy won’t start** | [**Classic · build 5**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Classic-5-CoreDuo.zip) | Try the fallback monitor. It needs Apple’s system Python 2 and PyObjC. |

[How to test and report your results](docs/release-1.9-beta.md) · [Model compatibility](docs/compatibility.md) · [Older Intel monitors](Legacy/README.md)

**Build 17** adds [Disable Turbo Boost](docs/guide.md#disable-turbo-boost) to the dashboard and menu bar on eligible Intel MacBook Pros. Turn it on to cap the CPU at its base frequency on both battery and AC. Turn it off to allow boosting again. Each change requires administrator approval. A restart clears the cap. EPP and Low Power Mode stay unchanged.

The EPP helper retries the initial read if macOS is still loading its CPU policy at startup. It clears stale EPP confirmations after wake, preserves manual overrides and checks workload scales on MacBookPro15,4 and 16,3 before allowing a change. When macOS overrides EPP, writes pause and eligible Macs can use **Inspect workload table** to view the underlying settings.

**Legacy 6** checks recovering CPU temperature sensors on the next sample and shows the CPU speed limit when macOS reports one. Legacy and Classic are read-only monitors. Physical testing on a Core Duo is still needed.

**Testing status** — On a MacBookPro16,1 with an i9-9880H running Ventura 13.7.8 (22H730), the new cap held at 2.30 GHz under load and the original 4.80 GHz ceiling was restored. Other Macs still need testing. EPP writes were simulated across 41 Apple profiles for 14 candidate model identifiers. Only the earlier build 12 has passed a live EPP write and restore on that configuration. See the [testing notes](docs/compatibility.md#evidence-for-this-beta).

The [stable 1.8 release](https://github.com/tonydxb1/ShiftControl/releases/tag/v1.8) targets that exact i9 configuration.

![Build 17 dashboard with the Disable Turbo Boost switch at bottom right, below the CPU temperature chart](docs/dashboard.png)

*The dashboard shows an example setup with live readings. You can edit all three presets.*

| Preset | Default EPP | Example EPP | Example use |
| --- | ---: | ---: | --- |
| Performance | 0 | 128 | Plugged in |
| Balanced | 128 | 160 | Manual |
| Efficiency | 255 | 180 | On battery |

## What it does

ShiftControl sets Intel Speed Shift’s **Energy Performance Preference (EPP)** from 0 to 255. Lower values favor performance. Higher values favor efficiency. The CPU can still boost under load unless a separate limit prevents it.

- Edit **Performance**, **Balanced** and **Efficiency**, then assign a preset to battery or charger power.
- Watch CPU frequency, temperature and per-thread load. Charts mark adjustments and compare readings before and after each change.
- Check the default and all seven macOS workload preferences. Use **Reapply** to send the same EPP again.
- Optionally restore a verified setting at boot and recheck it after wake or power changes, even with the app closed.
- Toggle Low Power Mode separately for the current power source.

The app reads the macOS CPU policy. It cannot verify the EPP register on each logical processor. macOS manages legacy SpeedStep.

## Test 1.9 beta

1. Choose the ZIP for your macOS version above and extract the entire folder. The main app and Legacy are ad-hoc signed. Classic is unsigned. None are notarized. Keep macOS security protections enabled and only run code you trust.
2. On macOS 11 or later, open **Check Compatibility.command** beside **ShiftControl.app** or run the command below in the extracted folder. The check needs no password, changes no settings and uploads nothing.
3. [Share the result](https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml) after reviewing the text. Successes, unavailable controls and errors all help. You can stop here.
4. To explore the dashboard, quit other copies first. Keep your existing app if it installed any services. See the [guide](docs/guide.md#before-upgrading-or-uninstalling) before switching builds.

```sh
./ShiftControl.app/Contents/MacOS/ShiftControl --compatibility
```

<p><img src="docs/menu.png" width="306" alt="Menu bar summary with sample EPP, CPU speed and temperature"></p>

Closing the dashboard leaves the menu bar item available. To start with the window hidden, launch the stopped app with `open -a ShiftControl --args --menu-bar`.

## Permissions and removal

ShiftControl uses a private, build-specific XCPM interface. Review the [helper source](Helper/) before granting administrator access. Manual policy reads and writes require approval. Applying EPP changes all workload classes, including short real-time work, and can affect responsiveness, heat and battery life.

Auto Switch and Restore EPP at boot are optional system services. Enabling them requires administrator approval. They run as root, independently of the app, and do not store your password. Auto Switch checks the assigned policy about once a minute while awake and corrects mismatches. [See the guide](docs/guide.md) for override behavior, recovery and installed paths.

**Before removing the app or replacing it with a different build**, use the original app to select **Keep current** for both power sources and save. Turn off **Restore EPP at boot**. The removal check expects the installed Auto Switch helper to match the copy embedded in that app. Choose **Apple defaults** if you also want to undo the active EPP setting. Quit ShiftControl and remove the app.

## Build from source

Use an Intel Mac with Xcode 15.2 and the beta source folder. The scripts use the selected macOS SDK and do not fetch dependencies. The full offline suite needs Python 3 and the 14 Apple board resources present on the Ventura test system. Missing profiles are reported explicitly.

```sh
./build.sh
./Build/ShiftControl.app/Contents/MacOS/ShiftControl --compatibility
./test.sh
./Legacy/test.sh
./Legacy/build-classic.sh
./package-beta.sh
```

The app is written to `Build/ShiftControl.app`. The packaging script bundles the three existing builds with test instructions, extracts them to verify their contents and prints the output folder. The default Legacy package is 64-bit on Ventura. Follow the [combined Intel build instructions](Legacy/README.md#build-both-intel-architectures-on-ventura) to include i386 as well. Building and testing do not install background services. The tests use simulated CPU transactions and extract test fixtures from local system files into the ignored `Build/` directory.

[App source](App/) · [Helpers](Helper/) · [Tests](Tests/) · [MIT license](LICENSE)
