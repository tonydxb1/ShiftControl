<p align="center">
  <img src="Icon/Preview.png" width="100" alt="ShiftControl app icon">
</p>

<h1 align="center">ShiftControl</h1>

<p align="center">Set Intel Speed Shift preferences from the macOS menu bar.</p>

<p align="center">
  <a href="https://github.com/tonydxb1/ShiftControl/releases/download/v1.8/ShiftControl-1.8-macOS-Intel.zip"><strong>Download 1.8 for Intel Mac</strong></a> ·
  <a href="https://github.com/tonydxb1/ShiftControl/releases/tag/v1.8">Release notes and checksum</a> ·
  <a href="docs/guide.md">User guide</a>
</p>

## Test ShiftControl 1.9 beta on an Intel MacBook Pro

| macOS on your Intel MacBook Pro | Download one ZIP | First test |
| --- | --- | --- |
| **11 Big Sur or newer** | [**ShiftControl 1.9 beta · build 17**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-1.9-beta-17-Intel.zip) | Run **Check Compatibility.command**. Then try the dashboard and menu bar. |
| **10.5 Leopard through 10.15 Catalina** | [**Legacy · build 6**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Legacy-6-Intel.zip) | Open the native monitor and click the CPU percentage. The same app covers 32-bit Core Duo and 64-bit Intel. |
| **10.5 or 10.6 only, if Legacy won’t start** | [**Classic · build 5**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Classic-5-CoreDuo.zip) | Try the fallback monitor. It needs Apple’s system Python 2 and PyObjC. |

[Testing instructions and release notes](https://github.com/tonydxb1/ShiftControl/releases/tag/v1.9-beta) · [Report a result](https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml) · [Model compatibility](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/compatibility.md)

**Build 17** adds [Disable Turbo Boost](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/guide.md#disable-turbo-boost) to the dashboard and menu bar on eligible Intel MacBook Pros. Turn it on to cap the CPU at its base frequency on both battery and AC. Turn it off to allow boosting again. Each change requires administrator approval. A restart clears the cap. EPP and Low Power Mode stay unchanged.

**Legacy 6** recovers temperature readings more quickly and shows the macOS CPU speed limit when available. Legacy and Classic are read-only monitors.

The basic check requires no administrator password, changes no power settings and uploads nothing. These builds are experimental and have no Apple notarization. Physical testing is still needed on other models. [Read the upgrade instructions](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/guide.md#before-upgrading-or-uninstalling) if you already use Auto Switch or boot restore.

## Stable release 1.8

> [!IMPORTANT]
> **Stable 1.8 requirements** — ShiftControl 1.8 requires a `MacBookPro16,1` with an Intel Core i9-9880H and macOS Ventura 13.7.8 **build 22H730**. The CPU controls check this configuration before making changes. Other Intel models, other OS builds and Apple silicon are unsupported in 1.8.

![ShiftControl dashboard with an EPP dial, three editable presets, CPU load, frequency and temperature](docs/dashboard.png)

*The dashboard shows an example setup with live readings. You can edit all three presets.*

| Preset | Default EPP | Example EPP | Example use |
| --- | ---: | ---: | --- |
| Performance | 0 | 128 | Plugged in |
| Balanced | 128 | 160 | Manual |
| Efficiency | 255 | 185 | On battery |

## What it does

ShiftControl sets Intel Speed Shift’s **Energy Performance Preference (EPP)** from 0 to 255. Lower values favor performance. Higher values favor efficiency. The CPU can still boost under load.

- Edit **Performance**, **Balanced** and **Efficiency**, then assign a preset to battery or charger power.
- Watch CPU frequency, temperature and per-thread load. Charts mark adjustments and compare readings before and after each change.
- Check the default and all seven macOS workload preferences. Use **Reapply** to send the same EPP again.
- Optionally restore a verified setting at boot and recheck it after wake or power changes, even with the app closed.
- Toggle Low Power Mode separately for the current power source.

The app reads the macOS CPU policy. It cannot verify the EPP register on each logical processor. macOS manages legacy SpeedStep.

## Getting started

1. Confirm the model, processor and OS build with the read-only commands below.
2. Download the ZIP and its `.sha256` file from the [release](https://github.com/tonydxb1/ShiftControl/releases/tag/v1.8). In the download directory, run `shasum -a 256 -c ShiftControl-1.8-macOS-Intel.zip.sha256`.
3. Extract the ZIP, move **ShiftControl.app** to Applications and open it. This build is ad-hoc signed and has no Apple notarization. macOS may block the download. You can also [build from source](#build-from-source).
4. Choose **Read EPP** first. When ready, choose a preset or enter a value, click **Apply EPP** and approve the macOS prompt. Use **Apple defaults** to restore the stock EPP profile.

```sh
sysctl -n hw.model
sysctl -n machdep.cpu.brand_string
sw_vers -buildVersion
```

<p><img src="docs/menu.png" width="306" alt="Menu bar summary with sample EPP, CPU speed and temperature"></p>

Closing the dashboard leaves the menu bar item available. To start with the window hidden, launch the stopped app with `open -a ShiftControl --args --menu-bar`.

## Permissions and removal

ShiftControl uses a private, build-specific XCPM interface. Review the [helper source](Helper/) before granting administrator access. Manual policy reads and writes require approval. Applying EPP changes all workload classes, including short real-time work, and can affect responsiveness, heat and battery life.

Auto Switch and Restore EPP at boot are optional system services. Enabling them requires administrator approval. They run as root, independently of the app, and do not store your password. Auto Switch checks the assigned policy about once a minute while awake and corrects mismatches. [See the guide](docs/guide.md) for override behavior, recovery and installed paths.

**Before removing the app or replacing it with a different build**, use the original app to select **Keep current** for both power sources and save. Turn off **Restore EPP at boot**. The removal check expects the installed Auto Switch helper to match the copy embedded in that app. Choose **Apple defaults** if you also want to undo the active EPP setting. Quit ShiftControl and remove the app.

## Build from source

The release was built on an Intel Mac with Xcode 15.2. The scripts use the selected macOS SDK and do not fetch dependencies. The test suite also needs Python 3 and the supported Mac’s system profile.

```sh
git clone https://github.com/tonydxb1/ShiftControl.git
cd ShiftControl
./build.sh
./test.sh
```

The app is written to `Build/ShiftControl.app`. Building and testing do not install background services. The tests use simulated CPU transactions and extract test fixtures from local system files into the ignored `Build/` directory.

[App source](App/) · [Helpers](Helper/) · [Tests](Tests/) · [MIT license](LICENSE)
