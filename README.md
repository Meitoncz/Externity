<div align="center">

<img src="design/icon/02-range.png" alt="Externity icon" width="144">

# Externity

**HDR calibration for external displays on macOS.** Set the real peak brightness of your monitor or TV and see what it does.

[![Latest release](https://img.shields.io/github/v/release/Meitoncz/Externity?display_name=tag&sort=semver&color=f9bb80&labelColor=2c1326&label=release)](https://github.com/Meitoncz/Externity/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/Meitoncz/Externity/total?color=f9bb80&labelColor=2c1326&label=downloads)](https://github.com/Meitoncz/Externity/releases)
[![License: GPL v3](https://img.shields.io/github/license/Meitoncz/Externity?color=e16a64&labelColor=2c1326)](LICENSE)
[![macOS 26+](https://img.shields.io/badge/macOS-26%2B%20%C2%B7%20Apple%20silicon-f9bb80?logo=apple&logoColor=white&labelColor=2c1326)](#-requirements)
[![Stars](https://img.shields.io/github/stars/Meitoncz/Externity?style=flat&color=e16a64&labelColor=2c1326)](https://github.com/Meitoncz/Externity/stargazers)
[![Open issues](https://img.shields.io/github/issues/Meitoncz/Externity?color=e16a64&labelColor=2c1326)](https://github.com/Meitoncz/Externity/issues)
[![Last commit](https://img.shields.io/github/last-commit/Meitoncz/Externity?color=f9bb80&labelColor=2c1326)](https://github.com/Meitoncz/Externity/commits/main)
[![CI](https://github.com/Meitoncz/Externity/actions/workflows/ci.yml/badge.svg)](https://github.com/Meitoncz/Externity/actions/workflows/ci.yml)

<img src="docs/images/main.png" alt="The Externity window showing a TV calibrated to 2,600 nits" width="600">

</div>

## ✨ What it does

macOS decides how bright HDR may get from the peak brightness your display reports. Many displays, TVs in particular, report a number that doesn't match what they can show, and macOS has no setting to correct it. Everything above the reported number is clipped.

Externity walks you through finding the right number by eye, much like the Windows HDR Calibration app, and tells macOS to use it.

- **Peak brightness**: a test pattern you adjust until it blends in, or a number you type in, up to 4,000 nits.
- **Ordinary content brightness**: how bright the desktop and websites are next to HDR, side by side.
- **Saturation**: a slight boost, compared on the same picture in SDR and HDR. The range is small on purpose, because a stronger boost makes macOS stop offering HDR video in Safari.
- **Rename, export and import** calibrations as a single `.icc` file.
- **Undo**: *Restore Original* puts back the brightness and color profile you had before.
- **BetterDisplay check**: warns you when [BetterDisplay](https://betterdisplay.pro) is changing the picture or could overwrite the calibration.
- **Ten languages**: English, Čeština, Deutsch, Español, Français, 日本語, 한국어, Português (Brasil), Українська, 简体中文. Not every translation has been checked by a native speaker, so corrections are welcome.

![Comparing saturation in SDR and HDR](docs/images/saturation.jpg)

## 📋 Requirements

- A Mac with Apple silicon and macOS 26 or newer
- An external display with HDR turned on in *System Settings › Displays*

## 📥 Installing

1. Download the `.dmg` from the [latest release](https://github.com/Meitoncz/Externity/releases/latest).
2. Open it and drag **Externity** into **Applications**.

## 🚀 Using it

1. Put the display in the picture mode you normally use and turn on HDR in macOS.
2. Open Externity and click **Calibrate**.
3. **Peak brightness:** drag right until the squares in the middle just blend together. If you already know the real value, type it in. The pattern can't go past what the display reports until you click **Unlock Measuring…**.
4. Set the **ordinary content brightness** and **saturation** to taste.
5. Name the calibration and save it. macOS asks for an administrator password, and the screen goes black for a few seconds while the display reloads.

The calibration stays active after you quit Externity. Nothing runs in the background.

## ⚠️ Good to know

- **This is calibration by eye.** It doesn't replace a colorimeter, and a number higher than the display can show costs you detail in highlights.
- **Dynamic tone mapping** in a TV changes the pattern's brightness with the content, so the squares may not blend at one exact point.
- **It has been tested on one display so far**, a TCL 55Q7C on macOS 27.2. Reports from other displays are welcome in [issues](https://github.com/Meitoncz/Externity/issues).
- **Two displays of the same model share the peak brightness**, because macOS stores it per model.
- **Reloading the display uses an undocumented macOS function.** It may stop working after a macOS update, and it clears a virtual EDID set by another app.
- **Before uninstalling**, click **Restore Original**. Deleting the app alone leaves the calibration in place.

<details>
<summary>What Externity changes on your Mac</summary>

| What | Where |
|---|---|
| Peak brightness | `DisplayMaxLuminance` in `/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-…/DisplayProductID-…`; other keys in the file are kept |
| Saturation | A color profile in `~/Library/ColorSync/Profiles`, assigned to the display |
| Your calibration and the original state | `~/Library/Application Support/Externity` |

Externity makes no network connections and collects nothing.

</details>

## 🛠️ Building from source

Needs Xcode 27.

```sh
swift test
xcodebuild -project Externity.xcodeproj -scheme Externity -derivedDataPath build CODE_SIGN_IDENTITY=- build
open build/Build/Products/Debug/Externity.app
```

`App/` is the SwiftUI app and `Core/` holds the logic that can be tested without a display. Measurements and the reasoning behind the design are in [docs/research.md](docs/research.md).

## ⚖️ License

[GPL-3.0](LICENSE). Externity was built with the help of AI, and the sample picture is AI-generated. It isn't affiliated with Apple, Microsoft or BetterDisplay.
