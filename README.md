<p align="right">
  <strong>简体中文</strong> | <a href="README.en.md">English</a>
</p>

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/AppIcon-Dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="Resources/AppIcon-Light.png" />
    <img src="Resources/AppIcon-Light.png" width="128" height="128" alt="MM3A Control 图标" />
  </picture>

  <h1>MM3A Control</h1>

  <p>
    <strong>像系统原生音频设备一样控制你的水月雨 MOONDROP MM3A 桌面音箱。</strong><br />
    macOS 原生菜单栏硬件音量控制工具 —— 基于 USB HID 直调内部 DSP 增益，无需虚拟声卡与重采样。
  </p>

  <p>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/Swift-5.10%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.10+" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>

  <br />

  <img src=".github/screenshot-hero.png" width="720" alt="MM3A Control 菜单栏弹窗与偏好设置" />
</div>

<br />

## 为什么选择 MM3A Control？

macOS 默认对 USB DAC / 有源数字音箱不提供系统级硬件音量调节。通常要么安装第三方虚拟声卡（引入延迟、重采样与额外开销），要么每次在系统设置或水月雨网页控制台里手动调整。

**MM3A Control** 直接通过 **MOONDROP MM3A** 的 USB HID 接口实时读写内部 DSP 前置增益（`PRE_GAIN 0x23`），保持 Bit-Perfect 数字音频直通的同时，带来完全原生体验的菜单栏滑块、键盘音量键与屏幕 OSD 提示。

> [!NOTE]
> 使用前，请将音箱背后的音量旋钮调至最大，以获得最佳效果。

## 主要特性

- **硬件级 USB HID 控制（不损 Flash）**：日常音量调节仅写入音箱运行态内存（不触发 `OFFSET_SAVE_FLASH 0x04`）；需要断电保留时可在设备页手动点击「保存音量至设备」。
- **控制中心风格菜单栏弹窗**：深色半透明毛玻璃弹窗，内置胶囊音量滑块、点击静音开关、滚轮调音与实时百分比 / dB 读数。
- **接管标准音量键与原生 OSD**：支持接管 Mac 键盘 `F10` / `F11` / `F12`（按住 `Option + Shift` 可进行 1/4 格精细调节），可选「仅在 MM3A 为默认输出时响应」，并支持原生风格 OSD、反馈提示音与多显示器定位（跟随鼠标所在屏幕 / 主显示器）。
- **免权限全局自定义快捷键**：内置基于 Carbon `RegisterEventHotKey` 的全局热键录制（增大音量、减小音量、静音切换），无需辅助功能权限即可在外接机械键盘上全局使用。
- **PEQ 防削波保护与只读查看**：自动读取音箱当前 8 段 PEQ 参数并计算正增益峰值，限制 100% 音量上限（如 `-1.5 dB`）防止数字削波；设备页可查看固件版本、当前 EQ 槽位、指示灯开关与左右声道反转（若固件支持）。
- **原生体验与个性化细节**：
  - 支持浅色 / 深色 / 着色外观自适应的矢量 SVG 应用图标，菜单栏可选动态喇叭图标、MM3A 矢量音箱图标（未连接时自动半透明变暗）或完全隐藏菜单栏图标。
  - 原生支持「简体中文」与「English」，支持应用内热切换与平滑高度动画。
  - 内置单实例保护（重复打开直接唤起设置）、首次启动权限引导、`os.Logger` 结构化日志与一键导出诊断报告。

## 设置界面一览

<table>
  <tr>
    <td align="center" width="50%">
      <img src=".github/screenshot-general.png" alt="通用设置" /><br />
      <sub><strong>通用</strong> · 滑杆行为、防削波上限、语言与菜单栏图标</sub>
    </td>
    <td align="center" width="50%">
      <img src=".github/screenshot-keyboard.png" alt="键盘设置" /><br />
      <sub><strong>键盘</strong> · 系统音量键、多屏 OSD 与全局快捷键</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src=".github/screenshot-device.png" alt="设备设置" /><br />
      <sub><strong>设备</strong> · 固件信息、指示灯、保存至设备与 8 段 PEQ</sub>
    </td>
    <td align="center" width="50%">
      <img src=".github/screenshot-about.png" alt="关于" /><br />
      <sub><strong>关于</strong> · 自适应图标、诊断日志导出与仓库信息</sub>
    </td>
  </tr>
</table>

## 编译与安装

### 环境要求

- **系统**：macOS 14.0 (Sonoma) 或更高版本
- **编译工具**：Xcode 15+ / Swift 5.10+
- **硬件**：通过 USB 连接的 **MOONDROP MM3A**（已验证固件 `1.2.5`）

### 从源码编译

```bash
git clone https://github.com/aclgh/MM3AControl.git
cd MM3AControl
chmod +x scripts/build-app.sh
./scripts/build-app.sh
```

打包完成后会生成 `build/MM3AControl.app`，直接运行或拖入 `/Applications`：

```bash
open build/MM3AControl.app
```

只读硬件探测（不会修改音箱任何状态）：

```bash
build/MM3AControl.app/Contents/MacOS/MM3AControl --probe
```

## 权限说明

- **菜单栏滑块、USB HID 调音与全局自定义快捷键**：通过系统 `IOKit` 与 `Carbon` 接口直接工作，**无需任何特殊权限**。
- **接管 Mac 标准键盘音量键（`F10` / `F11` / `F12`）**：需在「系统设置 → 隐私与安全性 → 辅助功能」中勾选允许 `MM3AControl`。
  - *提示：若重编译替换了 `.app` 导致签名变化，需在辅助功能列表中先移除再重新勾选。*

<details>
<summary><strong>HID 协议概览（点击展开）</strong></summary>

- **USB 设备标识**：`VID 0x35D8`、`PID 0x012E`、`Report ID 0x4B`（自动探测精简帧 `4B/6B` 与 `64B` 填充帧）

| 指令字节 | 名称 | 读写 | 说明 |
| :--- | :--- | :--- | :--- |
| `0x04` | `OFFSET_SAVE_FLASH` | 写 | 仅在用户显式点击「保存音量至设备」时发送，将当前增益写入 Flash |
| `0x09` | `PEQ_BAND` | 读 | 读取 8 段参数均衡器的频率、Q 值、增益与滤波器类型 |
| `0x0C` | `FIRMWARE_VERSION` | 读 | 读取音箱固件版本号 |
| `0x0F` | `EQ_ACTIVE` | 读 | 读取当前激活的 EQ 槽位（`0` 监听 / `1` 音乐 / `2` 影院 / `3` 游戏 / `63` 自定义 PEQ） |
| `0x23` | `PRE_GAIN` | 读 / 写 | 实时调节 DSP 前置增益（仅写运行态内存，Q8.8 dB 定点数） |
| `0x28` | `LED` | 读 / 写 | 控制设备状态指示灯开关 |
| `0x30` | `LR_REVERSE` | 读 / 写 | 读取与切换左右声道反转（视固件支持情况） |

</details>

## 免责声明与致谢

- **免责声明**：本项目由爱好者个人独立开发，与 **水月雨（MOONDROP）** 公司无任何关联、合作或官方授权。文中提及的所有商标与产品名称均归其各自所有者所有。
- **致谢**：
  - 交互设计与偏好设置风格致敬优秀开源项目 [MonitorControl](https://github.com/MonitorControl/MonitorControl)。
  - 展示截图中的桌面壁纸绘师：[@neko_hio](https://x.com/neko_hio)。
  - 感谢 **Gemini Neon** 与 **Antigravity** 在开发和调试过程中的大力协助，让我得以在很短的时间内完成这款应用。

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
