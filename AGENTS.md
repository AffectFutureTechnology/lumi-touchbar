# AGENTS.md — Lumi 流光主程序开发上下文与协作规范

> 本文件是 **Antigravity** 与 **Claude（Code / Desktop）** 在本仓库共享的长期上下文单一真相源（`CLAUDE.md` 通过 `@AGENTS.md` 直接引用本文件）。

本仓库是定制版 macOS Touch Bar & 屏幕边缘流光应用 **Lumi 流光**（基于 `pock/pock`，分支 `custom`，`origin` 指向 `AffectFutureTechnology/lumi-touchbar`，`upstream` 指向 `pock/pock`），编译安装为 `/Applications/Lumi.app`（`CFBundleDisplayName = "Lumi 流光"`，`CFBundleIdentifier = "io.github.affectfuturetechnology.lumi"`，组件目录 `~/Library/Application Support/Lumi/Widgets/`）。首次启动自动从旧 `com.pigigaldi.pock` 复制迁移偏好与组件（标记键 `lumi.didMigrateFromPock`）。Xcode 工程、target、可执行文件、目录名为 `Lumi`（`Lumi.xcworkspace` / scheme `Lumi` / `QLLumiWidget`）；`PockKit` 与 `.pock` 组件格式保持兼容。

> 配套的 Now Playing 组件仓库位于同级目录 `../now-playing-widget/`。

---

## 0. 跨工具交接纪律（Antigravity ⇄ Claude）

- **开工必读**：开始任务前先阅读 `STATUS.md` 与 `git log -n 5`。
- **收工必写**：每完成一个阶段或切换工具前，更新 `STATUS.md`（控制在 1 页纸内），并以小步 `git commit` 提交；架构/命令变更同步更新本 `AGENTS.md`。
- **视觉改动先预览**：涉及 Logo、图标、Touch Bar 新版面或重大视觉调整时，**先渲染预览图给用户确认**，满意后再落代码与安装。
- **沟通语言**：全程简洁中文。

---

## 1. 构建、签名与安装

```bash
bash ./scripts/install.sh
```
> OneDrive 同步目录可能清除脚本 `+x` 权限，建议始终用 `bash ./scripts/install.sh` 调用。

脚本会自动完成：
1. 以 `Release` 配置通过 `xcodebuild` 编译 `Lumi.xcworkspace`（`-derivedDataPath` 默认在 `~/Library/Caches/LumiBuild`，避免污染 OneDrive）。
2. 退出运行中的 `Lumi` / `Touch Bar` / `Pock` 及 `mediaremote-adapter.pl`。
3. 复制到 `/Applications/Lumi.app` 并写入 `CFBundleDisplayName = Lumi 流光`。
4. 使用钥匙串中的持久化本地签名证书 **`Touch Bar Local Signing`** 签名且关闭 hardened runtime（保证重编后 macOS「辅助功能」权限不失效，第三方 `.pock` 组件可正常加载；验签用 `codesign -dv --verbose=2 "/Applications/Lumi.app"` 确认 `Authority=Touch Bar Local Signing` 与 `flags=0x0(none)`）。
5. 自动启动 `/Applications/Lumi.app`。

### 依赖管理（CocoaPods）
- 本机 CocoaPods 装在系统 Ruby 2.6 下，修改 `Podfile` 后需运行：
  ```bash
  PATH="$HOME/.gem/ruby/2.6.0/bin:$PATH" LANG=en_US.UTF-8 RUBYOPT="-rlogger" pod install
  ```
- **不要移除 `use_frameworks!`** 或把 `PockKit` / `TinyConstraints` 改为静态库，否则已安装的 `Dock.pock` 等第三方 widget 会因找不到 `@rpath/*.framework` 而失效。

---

## 2. 关键源码索引

| 模块 | 文件路径 | 说明 |
| --- | --- | --- |
| 偏好设置与预设 | `Lumi/Preferences/Preferences.swift` | `EscapeKeyMode`、AI 模块旧键、`LumiPreset`（白名单导入导出 esc/布局、`aiModule.*`、`NSTouchBarConfig: *`） |
| AI 模块注册表 | `Lumi/UI/TouchBar/AIModules/AIModule.swift`、`BuiltInAIModules.swift` | `esc`、Dock 按钮、Antigravity、Claude 桌面端、WorkBuddy 国内版、WorkBuddy 国际版、ChatGPT/Codex 快捷条、完成跑马灯 |
| 主 Touch Bar 控制器 | `Lumi/UI/TouchBar/LumiTouchBarController/LumiTouchBarController.swift` | 动态每 App ESC 规则、全局后台完成监听、AI 面板 push/pop/reassert、双击 Control 面板切换 |
| ESC 规则设置界面 | `Lumi/UI/Preferences/Controllers/EscapeKeySettingsViewController.swift` | 原生 GUI：4 种 ESC 策略、运行中 App 与 `/Applications` 选择器、宽度调节、辅助功能状态 |
| Antigravity 面板 | `Lumi/UI/TouchBar/AntigravityQuota/AntigravityQuotaService.swift`、`AntigravityQuotaTouchBarController.swift` | 只读 `accounts_v1.json` 与 `pricing_ledger_v1.json`；平铺 4 卡（Ctx >=80% 整卡变红 / 模型速度今日用量 / Gem 5h·7d / C·G 5h·7d） |
| Claude 桌面端面板 | `Lumi/UI/TouchBar/ClaudeDesktop/ClaudeDesktopStatusService.swift`、`ClaudeDesktopTouchBarController.swift` | `com.anthropic.claudefordesktop` 快捷条 + AX 只读按钮标签 + `selfCheckReport()` 适配自检 |
| WorkBuddy 双版本面板 | `Lumi/UI/TouchBar/WorkBuddy/WorkBuddyStatusService.swift`、`WorkBuddyTouchBarController.swift` | 全宽无 `esc`/无 `Dock`：国内版（`com.tencent.workbuddy.mac` 翡翠绿办公栏）与国际版（`com.workbuddy.workbuddy-ai` 绿白研究/编程栏）；AX 只读按钮识别 + 完成流光 |
| ChatGPT 快捷条 | `Lumi/UI/TouchBar/AntigravityQuota/AIQuickBarTouchBarController.swift` | `com.openai.codex`、`com.openai.chat` 快捷操作栏 |
| 跑马灯与屏幕边缘光带 | `Lumi/UI/TouchBar/AntigravityQuota/RainbowMarqueeEdgeOverlay.swift` | Touch Bar 用 30fps `evenOdd` 双段霓虹边框；全屏边缘光带用 GPU 360° 锥形 `CAGradientLayer` + `CAShapeLayer` 遮罩（支持自动/主屏/所有屏幕/关闭） |
| 分应用流光与自定义提醒 | `Lumi/UI/TouchBar/AIModules/MarqueeAlerts.swift` | 4 大内置 AI 来源（Claude 暖橙 / Antigravity Google 四色色带 / WorkBuddy 国内版翡翠绿 / WorkBuddy 国际版绿白分区色带）+「＋ 添加应用」自动取图标主色 + 滚动列表 + 仅后台提醒 + `lumi://glow` |
| 生命周期与状态栏图标 | `Lumi/AppController.swift`、`Lumi/AppDelegate.swift`、`Lumi/Utilities/HotKey.swift`、`Lumi/Private/TouchBarHelper.swift` | 双击 Control 隐藏/恢复、隐藏时切换 `lumi-status-paused` 图标、跨所有 function row 隐藏 `×` 按钮 |
| 命令行与 Hooks 文档 | `scripts/lumi-glow`、`docs/claude-code-hooks.md` | `lumi://glow?app=&color=&duration=` 命令行封装与 Claude Code / Codex 钩子示例 |
| 中英文本地化 | `Lumi/UI/Languages/zh-Hans.lproj/Localisations.strings`、`en.lproj/Localisations.strings` | 完整简体中文 / 英文界面 |
| 品牌与发布素材 | `Lumi/Bundle/Assets.xcassets/`、`branding/lumi/`、`docs/media/` | Liquid Glass「极光」AppIcon、`readme-banner.png`、`lumi-glow.gif`、`showcase-features.png` |

---

## 3. 踩过的关键坑（必读）

1. **不要使用 `touchBar.escapeKeyReplacementItemIdentifier`**：在 macOS 26 上会触发 `_NSFunctionRowRootView.width == 0` 冲突导致整个 Touch Bar 清空；必须把 `.lumiEscape` 作为普通 item 放在左侧并在 `TouchBarHelper.hideCloseButtonIfNeeded()` 中保护 `"esc"` 按钮。
2. **Touch Bar 可用宽度预算**：带 Control Strip（`placement = 0`）约 `716pt`（全宽约 `1000pt`）；左侧 `Dock` 按钮宽度需 `>= 52pt`。
3. **隐藏多余 `×` 关闭按钮**：`TouchBarHelper.hideCloseButtonIfNeeded()` 必须遍历**全部** `NSFunctionRowBackgroundColorView`，不能只取 `.first`。
4. **AI 面板被压下去**：目标应用重启/切回时需调用 `reassertOnTop()`。
5. **严格只读原则**：Antigravity 本地 JSON（`accounts_v1.json`、`pricing_ledger_v1.json`）、Claude / WorkBuddy AX 按钮标签、Dock `AXStatusLabel` 角标全部只读非敏感字段，绝不读凭据或对话内容；若数据源不存在需明确告知，绝不伪造数据。
6. **不直接改 `~/.claude/settings.json`**：由用户自己运行脚本或编辑。
7. **GitHub PAT 无 `workflow` scope**：本机 PAT 无法直接 push `.github/workflows/*.yml` 的改动；修改 workflow 需在 GitHub 网页端提交或为 PAT 补充 `workflow` 权限。
