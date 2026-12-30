<p align="center">
  <img src="Icon/Preview.png" width="100" alt="ShiftControl app icon">
</p>

<h1 align="center">ShiftControl</h1>

<p align="center">Set Intel Speed Shift preferences from the macOS menu bar.</p>

<p align="center">
  <a href="https://github.com/TonixDD/ShiftControl/releases/download/v1.8/ShiftControl-1.8-macOS-Intel.zip"><strong>Download 1.8 for Intel Mac</strong></a> ·
  <a href="https://github.com/TonixDD/ShiftControl/releases/tag/v1.8">Release notes and checksum</a> ·
  <a href="docs/guide.md">User guide</a>
</p>

## Intel MacBook Pro compatibility beta

This branch builds **ShiftControl 1.9 beta** for macOS 11 and later, plus two [read-only monitors for older systems](Legacy/README.md). The main app detects Speed Shift EPP, Low Power Mode and live sensors separately. See [test builds and the model matrix](docs/compatibility.md) before trying CPU controls.

**Only MacBookPro16,1 with an i9-9880H on Ventura 13.7.8 build 22H730 has passed a live EPP test.** The simulated test suite covers Apple profiles for 14 candidate model identifiers. Earlier MacBook Pros without hardware EPP can use the monitor.

The download above is the previous **1.8 release** for that exact i9 configuration. It does not include these beta changes.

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

## Getting started with 1.8

1. Confirm the model, processor and OS build with the read-only commands below.
2. Download the ZIP and its `.sha256` file from the [release](https://github.com/TonixDD/ShiftControl/releases/tag/v1.8). In the download directory, run `shasum -a 256 -c ShiftControl-1.8-macOS-Intel.zip.sha256`.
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

Use an Intel Mac with Xcode 15.2 and the beta source folder. The scripts use the selected macOS SDK and do not fetch dependencies. The full offline suite needs Python 3 and the 14 Apple board resources present on the Ventura test system. Missing profiles are reported explicitly.

```sh
./build.sh
./Build/ShiftControl.app/Contents/MacOS/ShiftControl --compatibility
./test.sh
./Legacy/test.sh
./Legacy/build-classic.sh
./package-beta.sh
```

The app is written to `Build/ShiftControl.app`. The packaging script bundles the three existing builds with test instructions, extracts them to verify their contents and prints the output folder. Building and testing do not install background services. The tests use simulated CPU transactions and extract test fixtures from local system files into the ignored `Build/` directory.

[App source](App/) · [Helpers](Helper/) · [Tests](Tests/) · [MIT license](LICENSE)
