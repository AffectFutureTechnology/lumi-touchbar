<p align="center">
  <img src="branding/lumi/readme-banner.png" width="840" alt="Lumi 流光 — Quiet edge-glow & AI Touch Bar for macOS"/>
</p>

<p align="center">
  <a href="https://github.com/AffectFutureTechnology/lumi-touchbar/releases/latest">
    <img alt="Release" src="https://img.shields.io/github/v/release/AffectFutureTechnology/lumi-touchbar?style=flat-square&color=38BDF8&label=Download"/>
  </a>
  <a href="https://github.com/AffectFutureTechnology/lumi-touchbar/actions/workflows/build.yml">
    <img alt="Build" src="https://img.shields.io/github/actions/workflow/status/AffectFutureTechnology/lumi-touchbar/build.yml?branch=main&style=flat-square&label=CI"/>
  </a>
  <img alt="macOS" src="https://img.shields.io/badge/macOS-10.15%2B%20%C2%B7%20tested%20on%2026-111827?style=flat-square&logo=apple"/>
  <img alt="Arch" src="https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-6366F1?style=flat-square"/>
  <img alt="License" src="https://img.shields.io/badge/License-MIT-10B981?style=flat-square"/>
</p>

<p align="center">
  <a href="https://github.com/AffectFutureTechnology/lumi-touchbar/releases/latest"><b>⬇️ 下载最新正式版</b></a> ·
  <a href="#功能">✨ 功能</a> ·
  <a href="#终端与-hooks">🔗 终端与 Hooks</a> ·
  <a href="#安装">📦 安装</a> ·
  <a href="#隐私">🔒 隐私</a> ·
  <a href="#english">🌐 English</a>
</p>

<br/>

<p align="center">
  <img src="docs/media/lumi-glow.gif" width="840" alt="Lumi 流光动态演示：Claude 暖橙、Antigravity Google 四色、微信与任意应用图标色"/>
</p>

<p align="center">
  <img src="docs/media/showcase-features.png" width="840" alt="Lumi 流光 Bento 核心功能总览"/>
</p>

---

## 功能

### 🌈 完成提醒流光（Touch Bar & 无触控栏 Mac 通用）
AI 一轮回复结束时（即使应用在后台），自动亮起 6 秒圆角霓虹光带：
- **分应用品牌配色**：Claude 暖橙流光、Antigravity Google 四色色带、微信绿、彩虹或自定义颜色，支持一键实机预览。
- **无触控栏 Mac 原生适配**：内置 **屏幕边缘光带**（自动 / 总是（主屏幕）/ 所有屏幕 / 关闭），由 GPU 360° 锥形渐变驱动，四边无缝流动且近零 CPU 占用；同时菜单栏 Lumi 图标同步变色。
- **不打扰设计**：默认开启「仅应用在后台时提醒」——人正看着对应窗口时不重复闪灯。

### 💬 微信与任意应用新消息提醒
在设置中开启微信提醒，或点 **「＋ 添加应用」** 加入任意 macOS 应用：
- **自动提取 App 图标主色**：添加时自动采样图标高饱和品牌色作为默认流光色，也可随时在色盘微调。
- **严格只读角标**：只读取 Dock 图标上的未读角标数字变化，绝不读取任何聊天或应用内容；默认关闭。

### 🤖 AI 应用专属 Touch Bar
在带 Touch Bar 的 MacBook Pro 上，切到对应应用自动换上专属面板，切走后恢复原有组件：

| 应用 | Touch Bar 内容 |
| --- | --- |
| **Antigravity / Antigravity IDE** | 上下文用量（≥ 80% 整卡变红）· 当前模型与速度 · 今日 Token 与费用 · Gemini / Claude·GPT 的 5h / 7d 额度与重置倒计时 |
| **Claude 桌面端** | 停止生成（仅生成中显示）· 新对话 ⌘N · 搜索 ⌘K · 当前模型 · 侧边栏 · 设置（附带「检查 Claude 桌面端适配…」一键自检） |
| **ChatGPT / Codex** | 常用快捷操作栏 |

### 🔗 终端与 Hooks（`lumi://glow`）
Lumi 注册了 `lumi://glow` URL Scheme，并附带轻量命令行脚本 `scripts/lumi-glow`，可一行接入 **Claude Code**、**Codex CLI**、Cursor 终端或任何长耗时构建脚本：

```bash
open -g "lumi://glow?app=claude"              # 使用 Claude 配色亮 6 秒
open -g "lumi://glow?color=FFD60A&duration=3" # 自定义颜色与时长（1.5–30 秒）
```

完整配置示例（Claude Code `Stop` / `Notification` 钩子、Codex `notify`）见 [docs/claude-code-hooks.md](docs/claude-code-hooks.md)。

### 🧩 一切都是组件
- **自由开关**：esc 键、Dock 按钮、各 AI 面板、完成流光都在「管理组件 → AI 组件」中独立开关，即时生效。
- **增强版 ESC 键**：四种策略（总是 / 仅指定 App / 除指定 App 外 / 永不显示），支持调整按键宽度。
- **双击 Control 快捷切换**：在 AI 应用里在「AI 面板 ↔ Dock 栏」之间切换；在其他应用里暂停/恢复 Lumi（暂停时菜单栏自动切换为暂停图标）。
- **预设导入 / 导出**：一键导出/恢复 ESC 规则、AI 模块和跑马灯配色（`高级 → 预设`）。
- **Now Playing 修复**：适配 macOS 15.4+ 收紧 MediaRemote 后的空白问题，配合定制版 `now-playing-widget`（集成 [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)）恢复歌曲信息与封面。
- **纯净本地**：完整简体中文 / English 界面，兼容 `.pock` 第三方组件，已移除下线的 AppCenter 遥测。

---

## 安装

### 方式一：直接从 GitHub Releases 下载（推荐，无需 Xcode）

前往 **[Releases 页面](https://github.com/AffectFutureTechnology/lumi-touchbar/releases/latest)** 下载最新的 `Lumi-v*.zip`（Apple Silicon & Intel 通用版）：

1. 解压并将 `Lumi.app` 拖入 `/Applications/`。
2. 因项目未购买苹果付费公证证书（采用免费 ad-hoc 签名），首次打开前请在终端执行一次解除隔离命令：
   ```bash
   xattr -cr /Applications/Lumi.app
   open /Applications/Lumi.app
   ```

> **提示**：升级 ad-hoc 签名版本后，如果「辅助功能」失效，在「系统设置 → 隐私与安全性 → 辅助功能」里将 Lumi 移除再重新勾选即可。

### 方式二：从源码编译（开发者 / 本地证书持久授权）

任意 macOS 10.15+ Mac 均可编译；需要 Xcode 和 CocoaPods，详见 [CONTRIBUTING.md](CONTRIBUTING.md)。

```bash
git clone https://github.com/AffectFutureTechnology/lumi-touchbar.git
cd lumi-touchbar
pod install
bash ./scripts/install.sh
```

`install.sh` 会以 Release 编译、签名、安装到 `/Applications/Lumi.app` 并启动。

> **签名说明**：脚本默认使用钥匙串里名为 `Touch Bar Local Signing` 的本地代码签名证书，
> 这样重新编译后「辅助功能」权限不会失效。没有该证书时可以：
> - 用自己的证书：`POCK_SIGN_IDENTITY="你的证书名" bash ./scripts/install.sh`
> - 临时 ad-hoc 签名：`ALLOW_ADHOC=1 bash ./scripts/install.sh`（每次编译后需重新授权辅助功能）

从官方 Pock 迁移过来时，Lumi 首次启动会**复制**原有偏好与已安装组件，不会改动原 Pock。

## 使用

1. 打开 Lumi，菜单栏会出现 Lumi 图标，偏好设置与组件管理都在这里。
2. 在「系统设置 → 隐私与安全性 → 辅助功能」中允许 Lumi（自定义 ESC、Dock 组件、Claude 状态读取、Dock 角标提醒需要）。
3. 在「管理组件 → AI 组件」里按需开关各模块；在「完成跑马灯」页可配置每个应用的颜色、屏幕边缘模式、后台才提醒，以及用「＋ 添加应用」加入新应用。
4. 双击 Control 切换 AI 面板 / Dock 栏（AI 应用里），或暂停 / 恢复 Lumi（其他应用里）。
5. 如果带 Touch Bar 的 Mac 没有显示 Lumi：在「系统设置 → 键盘 → 触控栏设置」中把「触控栏显示」设为「App 控制」，然后重新打开 Lumi。

## 隐私

详见 [PRIVACY.md](PRIVACY.md)：
- 不收集、不上传任何数据，无任何遥测。
- Antigravity 面板只**只读**本地统计文件（`accounts_v1.json`、`pricing_ledger_v1.json`），不读取凭据，也不修改 Antigravity。
- Claude 桌面端状态通过辅助功能只读按钮标签获得，不读取对话内容。
- 新消息提醒只读取 Dock 图标上的未读数字，不读取任何应用里的内容。

## 致谢

- [Pock](https://github.com/pock/pock) 与 PockKit — Pierluigi Galdi 及贡献者
- [now-playing-widget](https://github.com/pock/now-playing-widget)
- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) — ungive

Lumi 是个人维护的非官方分支，与 Pock 原作者无关。

## 许可证

[MIT](LICENSE.md)，沿用 Pock 原有许可证与版权声明。

---

## English

**Lumi** brings quiet, color-coded completion glows and context-aware AI controls to macOS (tested on macOS 15.4+ / 26), built on the open-source [Pock](https://github.com/pock/pock) widget manager.

- **Completion glow (Touch Bar & any Mac without one)** — lights a 6-second neon ring around the Touch Bar or seamlessly around your screen edge (GPU-accelerated 360° conic glow with multi-display support + menu bar icon tint) when an AI reply finishes. Per-app palettes (Claude orange, Google four-color bands, WeChat green, rainbow, or custom) and background-only suppression.
- **New-message alerts for any app** — WeChat, or any app you add with "+", automatically extracts a vibrant color from its app icon and glows when its Dock badge increases. Reads only the badge number, never message content.
- **Terminal & agent hooks (`lumi://glow`)** — trigger glows from Claude Code, Codex CLI, or long-running shell commands via `open -g "lumi://glow?app=claude"` or `scripts/lumi-glow` (see [docs/claude-code-hooks.md](docs/claude-code-hooks.md)).
- **Context-aware AI Touch Bars** — dedicated panels for Antigravity (context usage, model & speed, today's tokens/cost, 5h/7d quotas with live countdowns), Claude Desktop (stop, new chat, search, model, sidebar, settings + AX self-check) and ChatGPT / Codex.
- **Everything is modular** — toggle the Esc key, Dock button, AI panels, and alerts independently; export/import presets; double-Control flips between AI bars and Dock, or pauses Lumi with a paused menu bar icon.
- **Now Playing fixed** for macOS 15.4+ via [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter); AppCenter telemetry removed.

**Download:** Grab the universal `Lumi-v*.zip` from [GitHub Releases](https://github.com/AffectFutureTechnology/lumi-touchbar/releases/latest), move `Lumi.app` to `/Applications/`, and run `xattr -cr /Applications/Lumi.app && open /Applications/Lumi.app` once (ad-hoc signed, not notarized).

**Build from source:** `pod install && bash ./scripts/install.sh` (works on any macOS 10.15+ Mac with Xcode and CocoaPods; see [CONTRIBUTING.md](CONTRIBUTING.md)). Set `POCK_SIGN_IDENTITY` to your own certificate or `ALLOW_ADHOC=1` for ad-hoc signing.

**Privacy:** zero telemetry ([PRIVACY.md](PRIVACY.md)). Local read-only stats and accessibility labels only; no credentials or conversation content are ever read.

Unofficial fork, not affiliated with the Pock authors. MIT licensed.
