<p align="center">
  <img src="branding/lumi/readme-banner.png" width="800" alt="Lumi 流光 — Touch Bar enhancement for macOS"/>
</p>

<p align="center">
  <b>让 MacBook Touch Bar 重新有用起来。</b><br/>
  Lumi 流光基于开源项目 <a href="https://github.com/pock/pock">Pock</a> 打造，适配 macOS 15.4+ / 26，<br/>
  为 AI 编程工具、Now Playing 和日常快捷操作提供专属的 Touch Bar。
</p>

<p align="center">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-10.15%2B%20%C2%B7%20tested%20on%2026-111?logo=apple"/>
  <img alt="Swift" src="https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white"/>
  <img alt="License" src="https://img.shields.io/badge/license-MIT-blue"/>
  <img alt="Language" src="https://img.shields.io/badge/UI-简体中文%20%7C%20English-0aa"/>
</p>

<p align="center">
  <a href="#功能">功能</a> ·
  <a href="#安装">安装</a> ·
  <a href="#使用">使用</a> ·
  <a href="#隐私">隐私</a> ·
  <a href="#english">English</a>
</p>

---

## 功能

### 🤖 AI 应用专属 Touch Bar
切到对应应用时自动换上专属面板，切走后恢复原来的组件。

| 应用 | Touch Bar 内容 |
| --- | --- |
| **Antigravity / Antigravity IDE** | 上下文用量（≥ 80% 整卡变红）· 当前模型与速度 · 今日 Token 与费用 · Gemini / Claude·GPT 的 5h / 7d 额度与重置倒计时 |
| **Claude 桌面端** | 停止生成（仅生成中显示）· 新对话 ⌘N · 搜索 ⌘K · 当前模型 · 侧边栏 · 设置 |
| **ChatGPT / Codex** | 常用快捷操作栏 |

### 🌈 完成提醒跑马灯
AI 一轮回复结束时（即使应用在后台），Touch Bar 四周亮起 6 秒圆角霓虹光带。
每个应用可单独配色：Claude 暖橙、Antigravity 四色色带、彩虹或自定义颜色，带一键预览。

### 💬 新消息提醒
微信或任何你用「＋ 添加应用」加入的 App，Dock 图标出现未读角标或数字变大时，
Touch Bar 亮起你给它设定的颜色。只读取角标数字，不读取任何消息内容；默认关闭。

### 🧩 一切都是组件
esc 键、Dock 按钮、各个 AI 面板、完成提醒都在「组件管理 → 组件」里单独开关，改完立即生效。
用快捷键切换的话可以直接关掉 Dock 按钮；只在写代码时用 esc 的话，可以让它只在终端、编辑器里出现。

### ⎋ 增强版 ESC 键
四种显示策略：总是显示 / 仅指定 App 显示 / 除指定 App 外显示 / 永不显示。
在原生偏好设置窗口里从正在运行的 App 或 `/Applications` 添加规则，并调整按钮宽度。

### 🎵 Now Playing 修复
macOS 15.4 起系统收紧了 MediaRemote，原版 Now Playing 会变空白。
配套组件 [now-playing-widget](https://github.com/pock/now-playing-widget)（定制版）通过
[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) 恢复了歌曲信息与封面。

### 🧩 其它
- 双击 Control：在 Claude、Antigravity、ChatGPT 等 AI 应用里，在 AI 面板和 Dock 栏之间来回切换；在其他应用里显示 / 隐藏 Lumi
- 完整简体中文界面
- 兼容 Pock 的 `.pock` 组件（Dock、Status、Control Center 等）
- 移除了原版已下线的 AppCenter 遥测

## 安装

目前需要从源码编译（需要带 Touch Bar 的 MacBook Pro、Xcode 和 CocoaPods）。

```bash
git clone https://github.com/AffectFutureTechnology/lumi-touchbar.git
cd lumi-touchbar
pod install
./scripts/install.sh
```

`install.sh` 会以 Release 编译、签名、安装到 `/Applications/Lumi.app` 并启动。

> **签名说明**：脚本默认使用钥匙串里名为 `Touch Bar Local Signing` 的本地代码签名证书，
> 这样重新编译后「辅助功能」权限不会失效。没有该证书时可以：
> - 用自己的证书：`POCK_SIGN_IDENTITY="你的证书名" ./scripts/install.sh`
> - 临时 ad-hoc 签名：`ALLOW_ADHOC=1 ./scripts/install.sh`（每次编译后需重新授权辅助功能）

从官方 Pock 迁移过来时，Lumi 首次启动会**复制**原有偏好与已安装组件，不会改动原 Pock。

## 使用

1. 打开 Lumi，菜单栏会出现 Lumi 图标，偏好设置与组件管理都在这里。
2. 在「系统设置 → 隐私与安全性 → 辅助功能」中允许 Lumi（自定义 ESC、Dock 组件、Claude 状态读取需要）。
3. 在「组件管理」里按需开关 esc 键、Dock 按钮、各 AI 面板和完成提醒；完成提醒页可以给每个应用选颜色，或用「＋ 添加应用」加入新的提醒对象。
4. 双击 Control 切换 AI 面板 / Dock 栏（AI 应用里），或显示 / 隐藏 Lumi（其他应用里）。
5. 如果 Touch Bar 没有出现 Lumi：在「系统设置 → 键盘 → 触控栏设置」中把「触控栏显示」设为「App 控制」，然后重新打开 Lumi。

## 隐私

- 不收集、不上传任何数据。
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

**Lumi** is a Touch Bar enhancement for macOS, built on the open-source [Pock](https://github.com/pock/pock) widget manager and updated for macOS 15.4+ / 26.

- **Context-aware AI Touch Bars** — dedicated panels for Antigravity (context usage, model & speed, today's tokens/cost, 5h/7d quotas with live reset countdowns), Claude Desktop (stop, new chat, search, model, sidebar, settings) and ChatGPT / Codex.
- **Completion marquee** — a 6-second neon edge glow around the Touch Bar when an AI reply finishes, even in the background; per-app colours (brand / rainbow / custom) with live preview.
- **New-message alerts** — WeChat, or any app you add with "+", lights the Touch Bar in its own colour when its Dock badge appears or goes up. Only the badge number is read.
- **Everything is a component** — the Esc key, the Dock button, each AI panel and the alerts are switched on or off individually in the widgets manager.
- **Smarter Esc key** — always / only in chosen apps / everywhere except chosen apps / never, with a native settings window.
- **Now Playing fixed** for macOS 15.4+ via [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter).
- Double-Control flips between the AI panel and the Dock bar inside AI apps, and shows / hides Lumi elsewhere; full Simplified Chinese UI, compatible with existing `.pock` widgets, AppCenter telemetry removed.

**Build:** `pod install && ./scripts/install.sh` (needs a Touch Bar MacBook Pro, Xcode and CocoaPods). Set `POCK_SIGN_IDENTITY` to your own code-signing certificate, or `ALLOW_ADHOC=1` for ad-hoc signing (Accessibility permission must then be re-granted after each build).

**Privacy:** no telemetry. AI panels only read local, non-sensitive stats files and accessibility labels; no credentials or conversation content are read.

Unofficial fork, not affiliated with the Pock authors. MIT licensed.
