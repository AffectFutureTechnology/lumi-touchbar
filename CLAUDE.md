# CLAUDE.md — Touch Bar (Custom Pock) 主程序开发上下文

本仓库是用户定制版 Touch Bar 主程序（基于 `pock/pock`，分支 `custom`，上游 remote 为 `upstream`），品牌名 **Lumi 流光**，编译后安装为 `/Applications/Lumi.app`（`CFBundleDisplayName = "Lumi 流光"`，`CFBundleIdentifier = "io.github.affectfuturetechnology.lumi"`，组件目录 `~/Library/Application Support/Lumi/Widgets/`）。2026-12-08 起不再与官方 Pock 共用 Bundle ID；首次启动由 `AppDelegate.migrateFromLegacyPockIfNeeded()` 从 `com.pigigaldi.pock` 偏好与 `Application Support/Pock/Widgets` **复制**迁移（标记键 `lumi.didMigrateFromPock`）。2026-12-08 起 Xcode 工程、target、可执行文件、文件夹也改为 `Lumi`（`Lumi.xcworkspace` / scheme `Lumi` / `QLLumiWidget`）；`PockKit`、`.pock` 组件格式和 pock.app 组件下载地址保持不变（第三方组件依赖它们）。

> 配套的 Now Playing 组件仓库位于同级目录 `../now-playing-widget/`。

---

## 构建、签名与安装

```bash
./scripts/install.sh
```

脚本会自动完成：
1. 以 `Release` 配置通过 `xcodebuild` 编译 `Lumi.xcworkspace`（`-derivedDataPath` 默认为 `~/Library/Caches/TouchBarBuild/pock`，避免污染 OneDrive 同步目录）。
2. 退出运行中的 `Lumi` / `Touch Bar` / `Pock` 及 `mediaremote-adapter.pl`。
3. 复制到 `/Applications/Lumi.app` 并写入 `CFBundleDisplayName = Lumi 流光`；旧的 `/Applications/Touch Bar.app` 会被移到废纸篓。
4. 使用钥匙串中的持久化本地签名证书 **`Touch Bar Local Signing`** 签名（保证重编后 macOS「辅助功能」权限不失效；勿随意改回 `-` ad-hoc 签名）。
5. 自动启动 `/Applications/Lumi.app`。

### 依赖管理（CocoaPods）
- 本机 CocoaPods 安装在系统 Ruby 2.6 下，若修改 `Podfile` 需运行：
  ```bash
  PATH="$HOME/.gem/ruby/2.6.0/bin:$PATH" LANG=en_US.UTF-8 RUBYOPT="-rlogger" pod install
  ```
- **不要移除 `use_frameworks!`** 或把 `PockKit` / `TinyConstraints` 改为静态库，否则已安装的 `Dock.pock` 等第三方 widget 会因找不到 `@rpath/*.framework` 而无法加载。
- `Secrets.plist`（原 AppCenter 用）已从 Xcode 工程中移除，本地文件可留可删。

---

## 关键源码索引

| 模块 | 文件路径 | 说明 |
| --- | --- | --- |
| 偏好设置键值 | `Lumi/Preferences/Preferences.swift` | `EscapeKeyMode`、`escapeKeyApps`、`escapeKeyWidth`、`antigravityQuotaEnabled`、`antigravityQuotaShowCountdown`、`aiQuickBarsEnabled`、`aiCompletionMarqueeEnabled` |
| 主 Touch Bar 控制器 | `Lumi/UI/TouchBar/LumiTouchBarController/LumiTouchBarController.swift` | 动态每 App ESC 规则、全局后台完成跑马灯监听、AI 上下文面板 push/pop/reassert |
| ESC 规则设置界面 | `Lumi/UI/Preferences/Controllers/EscapeKeySettingsViewController.swift` | 原生 GUI：4 种 ESC 策略、运行中 App 选择器、`/Applications` 选择器、宽度调节、辅助功能状态检测 |
| Antigravity 额度监听 | `Lumi/UI/TouchBar/AntigravityQuota/AntigravityQuotaService.swift` | 只读监听 `~/Library/Application Support/AntigravityContextMeter/accounts_v1.json` 与 `~/.gemini/antigravity/pricing_ledger_v1.json` |
| Antigravity Touch Bar | `Lumi/UI/TouchBar/AntigravityQuota/AntigravityQuotaTouchBarController.swift` | 平铺 4 卡片：`[ESC] [Dock 52pt] [Ctx (>=80% 整卡变红)] [Model·TPS & 今日用量/费用] [Gem 5h/7d+倒计时] [C/G 5h/7d+倒计时]` |
| 完成跑马灯叠加层 | `Lumi/UI/TouchBar/AntigravityQuota/RainbowMarqueeEdgeOverlay.swift` | 30fps `evenOdd` 圆角中空双段 `NSGradient` 霓虹边框（`hitTest -> nil` 不挡触摸）；支持 `MarqueePalette`（流光渐变 / 分区色带） |
| 分应用跑马灯与微信提醒 | `Lumi/UI/TouchBar/AIModules/MarqueeAlerts.swift` | Claude 暖橙 / Antigravity Google 四色色带 / 微信绿（只读 Dock `AXStatusLabel` 未读数，默认关闭）+ 按应用配置（应用配色/彩虹/自定义颜色）与预览；「添加应用」可加入任意 App（Dock 角标数增加时按自定颜色提醒，`DockBadgeWatcher` 统一监听） |
| ChatGPT 快捷条 | `Lumi/UI/TouchBar/AntigravityQuota/AIQuickBarTouchBarController.swift` | 针对 `com.openai.codex`、`com.openai.chat` 的快捷操作栏 |
| Claude 桌面端快捷条 | `Lumi/UI/TouchBar/ClaudeDesktop/ClaudeDesktopTouchBarController.swift` | `com.anthropic.claudefordesktop` 前台时：`[ESC] [Dock] [停止(仅生成中)] [新对话 ⌘N] [搜索 ⌘K] [模型·当前模型名] [侧边栏] [设置 ⌘,]`（2026-12-04 按用户要求去掉状态/额度/Code/上下文卡片） |
| Claude 桌面端状态 | `Lumi/UI/TouchBar/ClaudeDesktop/ClaudeDesktopStatusService.swift` | 辅助功能(AX)只读按钮标签：Stop 按钮=生成中；模型按钮是 AXPopUpButton，中文标签「模型：Opus 5.5 中等」；回复结束触发彩虹跑马灯 |
| Claude Code 桥接（已停用） | `scripts/install-claude-bridge.sh --uninstall` | 额度面板已删；脚本只保留用于卸载已装进 ~/.claude/settings.json 的 hooks/状态栏 |
| 屏幕边缘光带 / lumi:// | `RainbowMarqueeEdgeOverlay.swift`（`ScreenEdgeGlowMode` 自动/总是/关闭，键 `aiModule.completionMarquee.screenEdge`，默认自动=没有触控栏时才亮屏幕边缘，菜单栏图标同时变色）、`MarqueeAlerts.handle(url:)` | `lumi://glow?app=&color=&duration=`，Info.plist 注册 `lumi` scheme；命令行 `scripts/lumi-glow`，钩子示例 `docs/claude-code-hooks.md` |
| 预设导出/导入 | `Preferences.swift` 里的 `LumiPreset` | 白名单：esc/布局键、`aiModule.*`、`NSTouchBarConfig: *`；不含第三方组件设置 |
| Claude 适配自检 | `ClaudeDesktopStatusService.selfCheckReport()` / `adapterLooksBroken` | 菜单「检查 Claude 桌面端适配…」；前台约 15 秒认不出任何按钮时菜单项出红色「!」 |
| 应用生命周期与切换 | `Lumi/AppController.swift`、`Lumi/Utilities/HotKey.swift`、`Lumi/Private/TouchBarHelper.swift` | 双击 Control 隐藏/恢复（`isHiddenByUser` + `minimize/deminimize`）、跨所有 function row 隐藏 `×` 按钮 |
| 中英文本地化 | `Lumi/UI/Languages/zh-Hans.lproj/Localisations.strings`、`en.lproj/Localisations.strings` | 完整简体中文菜单与提示 |
| 图标与品牌素材 | `Lumi/Bundle/Assets.xcassets/`、`branding/lumi/` | 2026-12-08 起用 Lumi「触控条胶囊」AppIcon；菜单栏模板图标为 `pock-inner-icon`（内容是 `LumiStatusTemplate.pdf`），暂停版 `lumi-status-paused` 已入库未使用；旧 V3 星环素材仍在 `branding/` |

---

## 踩过的关键坑（必读，避免重复踩雷）

1. **不要使用 `touchBar.escapeKeyReplacementItemIdentifier`**：
   - 在 macOS 26 上会触发 `_NSFunctionRowRootView.width == 0` AutoLayout 冲突，直接导致 Dock 和所有组件消失。
   - 正确做法：把自定义 `.pockEscape` 作为普通 item 放在 `CurrentItems[0]` / `defaultItemIdentifiers` 最左侧，并在 `TouchBarHelper.hideCloseButtonIfNeeded()` 中显式保护标题为 `"esc"` 的按钮不被隐藏。
2. **Touch Bar 可用宽度预算**：
   - 带 Control Strip（`placement = 0`）时实际可用宽度约 `716pt`（全宽约 `1000pt`）。
   - 左侧 `Dock` 按钮宽度需 `>= 52pt`，否则文字会截断为 `"D..."`。
3. **隐藏多余的 `×` 关闭按钮**：
   - 叠加 AI Touch Bar 时系统可能存在多个 `NSFunctionRow`，`TouchBarHelper.hideCloseButtonIfNeeded()` 必须遍历**全部**匹配 `NSFunctionRowBackgroundColorView` 的视图，而不是只取 `.first`。
4. **Antigravity 面板偶尔被系统/输入法压下去**：
   - 目标应用重启或切回时需调用 `reassertOnTop()` 重新置顶 overlay Touch Bar。
5. **Antigravity 本地 JSON 结构（严格只读）**：
   - `~/Library/Application Support/AntigravityContextMeter/accounts_v1.json`：`accounts[activeAccountEmail].quotaSnapshot.pools[]`（`shared_gemini_main`、`shared_3p_pool`），含 `5h`/`7d` 的 `remainingFraction`、`percentText`、`resetAtMs`、`resetTimeText`、`pace.tierKey`。
   - `~/.gemini/antigravity/pricing_ledger_v1.json`：`calls` 字典，上下文窗口取 `inputTokens + cacheReadTokens`，含 `model`、`streamingTps`、`costUSD`、`date`、`callId`、`updatedAt`。
   - 只读非敏感统计字段，禁止读取凭据或侵入修改 Antigravity 自身。

---

## 用户协作习惯

- 全程使用简洁中文交流。
- 涉及 **Logo / 图标 / 视觉大改** 时，**先出预览图让用户确认**，满意后再写入 `Assets.xcassets` 并编译安装。
- 用户偏好：Logo 设计喜欢**粗细渐进的星环/原子轨道感 + 正三角形稳定构图**，拒绝生硬等宽线条。
