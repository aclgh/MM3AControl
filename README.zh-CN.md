[English](README.md) | **简体中文**

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/AppIcon-Dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="Resources/AppIcon-Light.png" />
    <img src="Resources/AppIcon-Light.png" width="96" height="96" alt="MM3A Control 图标" />
  </picture>
</p>

<h1 align="center">MM3A Control</h1>

<p align="center">
  水月雨 <strong>MOONDROP MM3A</strong> 桌面音箱的 macOS 原生菜单栏硬件音量控制工具。
</p>

---

无需安装虚拟声卡、无需重采样、无需刷写音箱固件，**MM3A Control** 直接通过 **MOONDROP MM3A** 的 USB HID 接口（`VID 0x35D8`、`PID 0x012E`、`Report ID 0x4B`）实时调节内部 DSP 前置增益（`PRE_GAIN 0x23`）。

## 界面截图

*截图后续补充。*

## 特性

- **原生控制中心风格弹窗**：半透明深色毛玻璃菜单栏弹窗，提供胶囊音量滑块、内嵌静音开关、滚轮调音与实时百分比 / dB 读数。
- **矢量 SVG 图标与菜单栏自定义**：支持浅色/深色外观自适应的应用图标（`AppIcon.icon`），菜单栏可选动态音量喇叭或矢量 SVG MM3A 音箱图标，也支持隐藏菜单栏图标（再次打开应用即可唤起设置）。
- **接管系统音量键与自定义全局快捷键**：
  - 接管 `F10` / `F11` / `F12` 并显示原生风格 OSD（按住 `Option + Shift` 可进行 1/4 格精细调节），支持原生音量反馈提示音及多屏定位（鼠标所在屏幕 / 主显示器）。
  - 支持设为「仅在 MM3A 为默认输出时响应」。
  - 内置全局自定义快捷键录制（基于 Carbon `RegisterEventHotKey`），无需辅助功能权限即可全局生效。
- **不破坏 PEQ 曲线、不损耗 Flash**：
  - 日常音量调节仅写入运行态内存（不触发 `OFFSET_SAVE_FLASH 0x04`），并可在需要时手动点击「保存音量至设备」。
  - 自动读取音箱当前 8 段 PEQ 正增益峰值，限制 100% 音量防削波上限（如 `-1.5 dB`）。
- **原生 macOS 偏好设置窗口**：
  - **通用**：松开滑杆生效、平滑音量过渡、PEQ 防削波上限、音量衰减范围（`-36` / `-45` / `-60 dB`）、启动/唤醒同步、应用内即时中英文切换（带高度平滑动画）、菜单栏图标设置与登录时启动。
  - **键盘**：系统音量键接管、OSD 刻度与显示屏幕、调节反馈提示音、全局自定义快捷键与辅助功能权限状态。
  - **设备**：连接与默认输出设备状态、固件版本、当前 EQ 槽位、指示灯开关、左右声道反转（若固件支持）、保存音量至设备及 8 段 PEQ 只读参数表。
  - **关于**：版本信息与一键导出诊断日志（`os.Logger` + 设备状态快照）。
- **单实例防多开**：重复打开应用会自动唤起已有实例的设置窗口，避免多进程竞争 USB HID 设备。

## 环境要求

- macOS 14.0 (Sonoma) 或更高版本
- Xcode / Swift 5.10+（从源码编译时）
- 通过 USB 连接的水月雨 MOONDROP MM3A

## 编译与运行

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
```

打包完成后会生成 `build/MM3AControl.app`，可直接运行或移入 `/Applications`：

```bash
open build/MM3AControl.app
```

只读硬件探测（不修改音箱状态）：

```bash
build/MM3AControl.app/Contents/MacOS/MM3AControl --probe
```

## 权限说明

- **菜单栏滑块、USB 调音量与全局自定义快捷键**：通过 `IOKit` 与 `Carbon` 直接工作，**无需任何特殊权限**。
- **接管 Mac 标准键盘音量键（`F10` / `F11` / `F12`）**：需在「系统设置 → 隐私与安全性 → 辅助功能」中勾选 `MM3AControl`。

## HID 协议概览

- **USB 标识**：`VID 0x35D8`、`PID 0x012E`、`Report ID 0x4B`（自动探测精简帧 `4B/6B` 与 `64B` 填充帧）
- **指令**：`0x04`（`OFFSET_SAVE_FLASH`）、`0x09`（读取 PEQ 频段）、`0x0C`（固件版本）、`0x0F`（读取当前 EQ 槽位）、`0x23`（`PRE_GAIN` 读写）、`0x28`（指示灯读写）、`0x30`（左右声道反转读写）

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
