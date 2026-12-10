<p align="right">
  <a href="README.md">简体中文</a> | <strong>English</strong>
</p>

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/AppIcon-Dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="Resources/AppIcon-Light.png" />
    <img src="Resources/AppIcon-Light.png" width="128" height="128" alt="MM3A Control Icon" />
  </picture>

  <h1>MM3A Control</h1>

  <p>
    <strong>Control your MOONDROP MM3A desktop speakers like a native macOS audio device.</strong><br />
    A native macOS menu bar hardware volume controller via USB HID — no virtual audio drivers or resampling required.
  </p>

  <p>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/Swift-5.10%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.10+" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>

  <br />

  <img src=".github/screenshot-hero.png" width="720" alt="MM3A Control Popover and Preferences" />
</div>

<br />

## Why MM3A Control?

macOS does not expose native system volume control for many USB DACs and digital active speakers. Workarounds usually rely on virtual audio drivers (adding latency and resampling) or manually tweaking gain in a web configurator.

**MM3A Control** talks directly to the **MOONDROP MM3A** USB HID interface to adjust its internal DSP pre-gain (`PRE_GAIN 0x23`) in real time—keeping audio bit-perfect while giving you a native menu bar slider, keyboard volume keys, and an Apple-style OSD.

> [!NOTE]
> Before using the app, turn the physical volume knob on the back of the speaker all the way up for the best results.

## Features

- **Hardware USB HID Control (Flash-Safe)**: Normal volume changes write to RAM only (no `OFFSET_SAVE_FLASH 0x04` wear); explicitly click "Save Volume to Device" whenever you want persistence across power cycles.
- **Control Center-Style Popover**: Translucent dark popover with a capsule slider, embedded mute toggle, scroll-wheel adjustment, and live percentage / dB readout.
- **Native Media Keys & Multi-Monitor OSD**: Intercept `F10` / `F11` / `F12` (`Option + Shift` for 1/4-step fine adjustment) with optional "Respond only when MM3A is default output", native-style OSD, optional volume feedback sound, and multi-display placement (screen with mouse cursor or main display).
- **Zero-Permission Custom Global Shortcuts**: Record custom global shortcuts (`Volume Up`, `Volume Down`, `Mute Toggle`) backed by Carbon `RegisterEventHotKey`, working globally without Accessibility permission.
- **Automatic PEQ Headroom & Inspector**: Reads the active 8-band PEQ and caps 100% volume headroom (e.g., `-1.5 dB`) to prevent digital clipping; inspects firmware version, active EQ slot, LED toggle, and L/R swap (when supported by firmware).
- **Polished Native Details**:
  - Vector SVG app icon adapting to macOS Light, Dark, and Tinted appearances; choose between dynamic speaker SF Symbols, the vector MM3A speaker icon (dimmed/translucent when disconnected), or hide the menu bar icon entirely.
  - Built-in Simplified Chinese & English UI with instant in-app switching and animated layout resizing.
  - Single-instance guard (relaunching opens Settings), first-run onboarding prompt, `os.Logger` structured logging, and one-click diagnostic export.

## Preferences Overview

<table>
  <tr>
    <td align="center" width="50%">
      <img src=".github/screenshot-general.png" alt="General Settings" /><br />
      <sub><strong>General</strong> · Slider behavior, anti-clipping headroom, language & menu icon</sub>
    </td>
    <td align="center" width="50%">
      <img src=".github/screenshot-keyboard.png" alt="Keyboard Settings" /><br />
      <sub><strong>Keyboard</strong> · Media keys, multi-display OSD & custom global shortcuts</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src=".github/screenshot-device.png" alt="Device Settings" /><br />
      <sub><strong>Device</strong> · Firmware info, LED toggle, flash save & 8-band PEQ</sub>
    </td>
    <td align="center" width="50%">
      <img src=".github/screenshot-about.png" alt="About" /><br />
      <sub><strong>About</strong> · Adaptive icon, diagnostic export & repository info</sub>
    </td>
  </tr>
</table>

## Build & Install

### Requirements

- **OS**: macOS 14.0 (Sonoma) or later
- **Toolchain**: Xcode 15+ / Swift 5.10+
- **Hardware**: **MOONDROP MM3A** connected via USB (verified on firmware `1.2.5`)

### Building from Source

```bash
git clone https://github.com/aclgh/MM3AControl.git
cd MM3AControl
chmod +x scripts/build-app.sh
./scripts/build-app.sh
```

Launch the built `build/MM3AControl.app` or drag it into `/Applications`:

```bash
open build/MM3AControl.app
```

Read-only hardware probe (does not modify speaker state):

```bash
build/MM3AControl.app/Contents/MacOS/MM3AControl --probe
```

## Permissions

- **Menu bar slider, USB HID volume & custom global shortcuts**: Work out of the box via `IOKit` and `Carbon` with **no special permissions**.
- **Standard Mac volume keys (`F10` / `F11` / `F12`)**: Requires enabling `MM3AControl` under **System Settings → Privacy & Security → Accessibility**.
  - *Note: If you rebuild and replace the `.app` bundle, remove and re-add it in Accessibility if macOS invalidates the previous code signature.*

<details>
<summary><strong>HID Protocol Overview (click to expand)</strong></summary>

- **USB IDs**: `VID 0x35D8`, `PID 0x012E`, `Report ID 0x4B` (auto-detects compact `4B/6B` vs. `64B` padded frames)

| Command | Name | Access | Description |
| :--- | :--- | :--- | :--- |
| `0x04` | `OFFSET_SAVE_FLASH` | Write | Sent only when explicitly clicking "Save Volume to Device" to persist `PRE_GAIN` to Flash |
| `0x09` | `PEQ_BAND` | Read | Reads frequency, Q, gain, and filter type for each of the 8 PEQ bands |
| `0x0C` | `FIRMWARE_VERSION` | Read | Reads speaker firmware version string |
| `0x0F` | `EQ_ACTIVE` | Read | Reads active EQ slot (`0` Monitor / `1` Music / `2` Cinema / `3` Game / `63` Custom PEQ) |
| `0x23` | `PRE_GAIN` | R / W | Real-time RAM-only DSP pre-gain in Q8.8 fixed-point dB |
| `0x28` | `LED` | R / W | Reads and toggles status LED |
| `0x30` | `LR_REVERSE` | R / W | Reads and toggles L/R channel swap (if supported by firmware) |

</details>

## Disclaimer & Acknowledgements

- **Disclaimer**: This project is independently developed by an enthusiast and is **not affiliated with, endorsed by, or officially connected to MOONDROP**. All trademarks and product names belong to their respective owners.
- **Acknowledgements**:
  - UX and preferences layout inspired by [MonitorControl](https://github.com/MonitorControl/MonitorControl).
  - Desktop wallpaper artwork in the hero screenshot by [@neko_hio](https://x.com/neko_hio).
  - Thanks to **Gemini Neon** and **Antigravity** for their tremendous help with development and debugging, which made it possible to build this app in such a short time.

## License

Licensed under the [MIT License](LICENSE).
