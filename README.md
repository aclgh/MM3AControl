**English** | [简体中文](README.zh-CN.md)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/AppIcon-Dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="Resources/AppIcon-Light.png" />
    <img src="Resources/AppIcon-Light.png" width="96" height="96" alt="MM3A Control Icon" />
  </picture>
</p>

<h1 align="center">MM3A Control</h1>

<p align="center">
  Native macOS menu bar hardware volume controller for <strong>MOONDROP MM3A</strong> desktop speakers.
</p>

---

**MM3A Control** communicates directly with the **MOONDROP MM3A** USB HID interface (`VID 0x35D8`, `PID 0x012E`, `Report ID 0x4B`) to adjust internal DSP pre-gain (`PRE_GAIN 0x23`) in real time—without virtual audio drivers, audio resampling, or speaker firmware modification.

## Screenshots

*Screenshots coming soon.*

## Features

- **Native Control Center Popover**: Dark translucent macOS popover featuring a capsule volume slider, embedded mute toggle, scroll-wheel adjustment, and live dB / percentage readout.
- **Vector SVG Icons & Menu Bar Customization**: Adaptive macOS Light/Dark app icon (`AppIcon.icon`) and optional vector SVG speaker icon in the menu bar, or hide the menu bar icon completely (reopen Settings by launching the app again).
- **Hardware Media Keys & Custom Global Shortcuts**:
  - Intercept `F10` / `F11` / `F12` with native-style OSD HUD (`Option + Shift` for 1/4-step fine control), optional native volume feedback sound, and multi-display OSD placement (screen with mouse cursor or main display).
  - Optionally enable only when MM3A is the default macOS output device.
  - Record custom global shortcuts (Carbon `RegisterEventHotKey`) that work without Accessibility permission.
- **PEQ-Safe & Flash-Friendly**:
  - Normal volume adjustments write to RAM only (no `OFFSET_SAVE_FLASH 0x04` wear), with optional explicit "Save Volume to Device".
  - Automatically reads the active 8-band PEQ and caps 100% volume headroom (e.g., `-1.5 dB`) to prevent digital clipping.
- **Native Preferences Window**:
  - **General**: Release-to-commit slider, smooth transitions, anti-clipping headroom, volume range (`-36` / `-45` / `-60 dB`), launch/wake sync, instant English / Simplified Chinese switching with animated layout transitions, menu bar icon options, and launch at login.
  - **Keyboard**: Media key interception, OSD steps & display screen, sound feedback, custom global shortcuts, and Accessibility permission status.
  - **Device**: Connection & default output status, firmware version, active EQ slot, LED toggle, L/R channel swap (when supported by firmware), flash save, and read-only 8-band PEQ table.
  - **About**: App info and one-click diagnostic log export (`os.Logger` + device snapshot).
- **Single-Instance Guard**: Relaunching the app brings up Settings instead of spawning duplicate processes.

## Requirements

- macOS 14.0 (Sonoma) or later
- Xcode / Swift 5.10+ (for building from source)
- MOONDROP MM3A connected via USB

## Build & Run

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
```

Once built, launch `build/MM3AControl.app` or move it into `/Applications`:

```bash
open build/MM3AControl.app
```

Read-only hardware probe (does not modify speaker state):

```bash
build/MM3AControl.app/Contents/MacOS/MM3AControl --probe
```

## Permissions

- **Menu bar slider, USB HID volume & custom global shortcuts**: Work out of the box via `IOKit` and `Carbon` with **no special permissions**.
- **Standard Mac volume keys (`F10` / `F11` / `F12`)**: Requires granting Accessibility permission to `MM3AControl` in **System Settings → Privacy & Security → Accessibility**.

## HID Protocol Overview

- **USB IDs**: `VID 0x35D8`, `PID 0x012E`, `Report ID 0x4B` (auto-detects compact `4B/6B` vs. `64B` padded frames)
- **Commands**: `0x04` (`OFFSET_SAVE_FLASH`), `0x09` (PEQ band read), `0x0C` (firmware version), `0x0F` (active EQ slot read), `0x23` (`PRE_GAIN` R/W), `0x28` (LED R/W), `0x30` (L/R reverse R/W)

## License

This project is licensed under the [MIT License](LICENSE).
