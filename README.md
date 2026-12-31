<p align="center">
  <img src="Icon/Preview.png" width="92" alt="ShiftControl app icon">
</p>

<h1 align="center">ShiftControl</h1>

<p align="center">Choose an efficient CPU preset for battery power and switch back automatically when you plug in.</p>

<p align="center">
  <a href="https://github.com/tonydxb1/ShiftControl/releases/tag/v1.9-beta"><strong>Download 1.9 beta · build 17</strong></a> ·
  <a href="docs/build-17.md">Illustrated user guide</a> ·
  <a href="#stable-release-18">Stable 1.8</a> ·
  <a href="https://github.com/tonydxb1/ShiftControl/issues/new?template=intel-mac-report.yml">Report a result</a>
</p>

ShiftControl is a macOS menu bar app for Intel MacBook Pro. Set a different **Speed Shift** preference for battery and AC, turn **Low Power Mode** on for one power source, or temporarily **disable Turbo Boost**. The dashboard shows CPU speed, temperature and load as you work.

**Build 17 targets 2016–2020 Intel MacBook Pro models running macOS 11 or later.** Start with the compatibility check. ShiftControl checks each control independently. The Turbo Boost cap was tested on a Core i9-9880H running Ventura 13.7.8. Other configurations still need hardware testing.

[Choose a download](#choose-a-download) · [Battery setup](#save-power-on-battery) · [Menu bar](#use-the-menu-bar) · [Undo changes](docs/build-17.md#undo-changes)

![ShiftControl build 17 on battery. Efficiency is verified at EPP 180. CPU load, frequency and temperature are on the right, with three switches below.](docs/build-17/dashboard.png)

## Choose a download

Earlier Intel MacBook Pro models can try monitoring. MacBook Air, the 12-inch MacBook and Apple silicon are outside this release.

| Your Intel MacBook Pro | Download | What to expect |
| --- | --- | --- |
| macOS 11 Big Sur or later | [**1.9 beta · build 17**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-1.9-beta-17-Intel.zip) | Dashboard, menu bar and supported power controls. Includes Disable Turbo Boost. |
| Mac OS X 10.5 Leopard through macOS 10.15 Catalina | [**Legacy 6**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Legacy-6-Intel.zip) | Read-only native menu bar monitor for 32-bit and 64-bit Intel. |
| Mac OS X 10.5 or 10.6 if Legacy cannot launch | [**Classic 5**](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/ShiftControl-Classic-5-CoreDuo.zip) | Read-only fallback using Apple’s system Python 2 and PyObjC. |

[Model list and test evidence](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/docs/compatibility.md) · [SHA-256 checksums](https://github.com/tonydxb1/ShiftControl/releases/download/v1.9-beta/SHA256SUMS.txt) · [Legacy and Classic guide](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/Legacy/README.md)

## Getting started

1. Extract the entire build 17 ZIP. Open **Check Compatibility.command** beside **ShiftControl.app**. It runs locally, uploads nothing and needs no password.
2. Check the **Speed Shift**, **Turbo Boost** and **Low Power** lines. If you only want to monitor CPU readings, open the app and leave the controls alone.
3. For Speed Shift, open **ShiftControl.app**, click **Read EPP** and approve the macOS prompt. Confirm that a verified reading appears before making a change. If a control is unavailable, [check the reason](docs/build-17.md#troubleshooting).

> [!IMPORTANT]
> The downloads lack Apple notarization. The main and Legacy apps are ad-hoc signed. Classic is unsigned. Keep macOS security protections enabled. Manual CPU changes use a private macOS interface and require administrator approval. [Upgrading from another build?](docs/build-17.md#upgrade-or-uninstall) Keep the previous app until you have checked its helpers.

## Save power on battery

For writing, email and browsing, try **Low Power Mode** while unplugged if it’s available. This changes the battery profile only. To change CPU preferences when you connect or disconnect the charger, follow the example below.

**EPP** stands for **Energy Performance Preference**. Lower numbers favor responsiveness and higher numbers favor efficiency. The range is 0–255. EPP 180 can still allow the CPU to boost under load.

1. Click **Edit presets** above the dial. Enter **128** for Performance, **160** for Balanced and **180** for Efficiency. These are examples. The initial shortcuts are 0, 128 and 255.
2. Under **Automatic switching**, select **Efficiency** for **On battery** and **Performance** for **Plugged in**.
3. Click **Save** and approve the Auto Switch helper. It applies the assigned preset for the current power source and checks it after power changes and wake. It can run with the app closed.
4. Open the menu on battery and check **Last EPP** for 180. Plug in, wait a few seconds and check for 128. **Keep current** would leave the previous EPP in place.

| Set the two power assignments | Check the result after plugging in |
| :---: | :---: |
| <img src="docs/build-17/presets.png" width="492" alt="Edit EPP presets with Efficiency 180 on battery and Performance 128 plugged in"> | <img src="docs/build-17/menu.png" width="306" alt="Open ShiftControl menu on AC power with Performance checked, Last EPP 128, speed and temperature"> |

## Use the menu bar

Click the **speedometer** near the clock. Choosing a preset here applies it immediately after approval. On the dashboard, choosing a preset loads the dial first. Click **Apply EPP** to send it.

- **Close the window with ⌘W** to keep the menu icon. Sampling pauses while the window and menu are closed.
- **Open ShiftControl** brings back the dashboard. **Quit ShiftControl** removes the icon. Enabled background helpers continue to run.

## Which setting should I use?

| Your goal | Try this |
| --- | --- |
| Get more time away from a charger | Enable Low Power Mode on battery. Try Efficiency 180 separately and [compare battery drain](docs/build-17.md#check-battery-use). |
| Reduce brief CPU speed spikes during calls | Turn on **Disable Turbo Boost**. It caps the CPU at base speed on **both** power sources. Turn it off again before demanding work. A restart clears the cap. |
| Compile code or export video on AC | Check that Disable Turbo Boost is off. Check the AC Low Power Mode setting separately, then try Performance 128. |
| Avoid installing a service | Leave both assignments on **Keep current** and choose a preset manually. Leave **Restore EPP at boot** off. |

Auto Switch changes EPP only. It leaves Low Power Mode and the Turbo Boost cap alone. Battery life depends on your workload. [See how the controls interact, verify a change and restore defaults](docs/build-17.md).

## Stable release 1.8

**1.8 is specific to MacBookPro16,1 with a Core i9-9880H and Ventura 13.7.8 build 22H730.** It does not include the Turbo Boost switch. The source on the default branch is for 1.8. The screenshots and setup above show 1.9 beta build 17.

[Download stable 1.8](https://github.com/tonydxb1/ShiftControl/releases/download/v1.8/ShiftControl-1.8-macOS-Intel.zip) · [Release notes and checksum](https://github.com/tonydxb1/ShiftControl/releases/tag/v1.8) · [1.8 user guide](docs/guide.md) · [1.8 removal instructions](docs/guide.md#before-upgrading-or-uninstalling)

<details>
<summary>Check the Mac and verify the 1.8 download</summary>

Run these read-only commands in Terminal to check the model, processor and macOS build.

```sh
sysctl -n hw.model
sysctl -n machdep.cpu.brand_string
sw_vers -buildVersion
```

Download the 1.8 ZIP and its matching checksum file to the same folder and run this command there.

```sh
shasum -a 256 -c ShiftControl-1.8-macOS-Intel.zip.sha256
```

</details>

## Build from source

Use an Intel Mac with Xcode 15.2. To build the beta shown above, check out its tag explicitly.

```sh
git clone --branch v1.9-beta --single-branch https://github.com/tonydxb1/ShiftControl.git
cd ShiftControl
./build.sh
./test.sh
```

For stable 1.8, use `--branch v1.8` instead. The app is written to `Build/ShiftControl.app`. Tests use simulated CPU transactions, Python 3 and local Apple profiles. Neither command installs a background service. [Beta build details](https://github.com/tonydxb1/ShiftControl/blob/v1.9-beta/README.md#build-from-source)

[Build 17 app source](https://github.com/tonydxb1/ShiftControl/tree/v1.9-beta/App) · [Helpers](https://github.com/tonydxb1/ShiftControl/tree/v1.9-beta/Helper) · [Tests](https://github.com/tonydxb1/ShiftControl/tree/v1.9-beta/Tests) · [MIT license](LICENSE)
