# Handoff: per-app marquee colors + WeChat alert (2026-12-04)

Written for whoever continues this work (e.g. Antigravity). Read CLAUDE.md first.

## Hard rules
- Sign with the "Touch Bar Local Signing" certificate. Verify with `codesign -dv --verbose=2 <app>` (look for `Authority=Touch Bar Local Signing`; plain `-dv` hides it).
- Keep `use_frameworks!` in the Podfile.
- Never read or touch credentials. Antigravity data is read-only.
- If a data source doesn't exist, say so; never fake data.
- Commit in small steps. Talk to the user in Chinese.
- Before a big visual change, show the user preview images and install only after they confirm (CLAUDE.md).
- Build/install: `bash ./scripts/install.sh` (scripts lost the +x bit in OneDrive, so call them with `bash`).
- Don't edit `~/.claude/settings.json` yourself; the user runs such scripts.

## The user's request (verbatim)
「claude的会话完成时跑马灯提醒改成Claude的图标的颜色提醒，antigravity会话完成时是google的配色跑马灯提醒，微信的信息提醒就是对应app图标的提醒，或者增加跑马灯提醒颜色的设置。」

Meaning:
1. Claude Desktop reply finished -> marquee in Claude orange (#D97757, #F2B08F, #C15F3C, #E8956F).
2. Antigravity session finished -> Google four colors (#4285F4, #EA4335, #FBBC05, #34A853), as bands.
3. WeChat new message -> WeChat green (#07C160 ...). Signal: only the unread badge on WeChat's Dock icon (Dock AX tree, `AXApplicationDockItem` -> `AXStatusLabel`). Never read message content. Off by default.
4. Settings in the marquee module (Widgets manager > AI Widgets > completion marquee): per app choose 品牌色 / 彩虹 / 自定义颜色 (NSColorWell), a preview button per app, and the WeChat on/off checkbox.

## Done (uncommitted work committed with this file)
- `Pock/UI/TouchBar/AntigravityQuota/RainbowMarqueeEdgeOverlay.swift`: new `MarqueePalette` (cyclic color stops, optional bands); `trigger(duration:palette:)` with default `.rainbow` so old callers still work. The gradient is built once per trigger and only shifted each frame (no per-frame NSGradient).
- `Pock/UI/TouchBar/AIModules/MarqueeAlerts.swift` (NEW, not yet in the Xcode project): palettes `.claude/.google/.wechat/.single(color)`, `MarqueeAlertSource`, `MarqueeStyle`, `MarqueeAlerts` (defaults `aiModule.completionMarquee.style.<source>`, `.color.<source>` hex, `.wechat` Bool; `fire(_:)`, `preview(_:)`), `WeChatBadgeWatcher` (2s poll, fires when the count rises; `sync()` starts/stops it), `MarqueeAlertsSettingsViewController`.
- Not compiled yet. Expect small compile fixes.

## Still to do
1. Add `MarqueeAlerts.swift` to `Pock.xcodeproj/project.pbxproj`: a PBXFileReference + PBXBuildFile, in the AIModules group (`0E0389AFDDD63E50D41840B6`) and the Pock target's Sources phase (next to `BuiltInAIModules.swift`, build file `737926BDB6E2EFC123E59B0C`).
2. Wire the triggers:
   - `ClaudeDesktop/ClaudeDesktopStatusService.swift` ~line 253: replace the guard + `RainbowMarqueeEdgeOverlay.shared.trigger(duration: 6.0)` with `MarqueeAlerts.fire(.claude)` (keep the notification post).
   - `PockTouchBarController/PockTouchBarController.swift` `updateCompletionWatcher()` ~line 137: `MarqueeAlerts.fire(.antigravity)`.
   - Call `WeChatBadgeWatcher.shared.sync()` in `updateCompletionWatcher()` (runs at start and on `.didChangeAIModuleSettings`).
3. `AIModules/BuiltInAIModules.swift` `CompletionMarqueeAIModule.makeSettingsViewController()` -> return `MarqueeAlertsSettingsViewController()`.
4. Strings in `Pock/UI/Languages/zh-Hans.lproj` and `en.lproj/Localisations.strings`:
   `ai-module.completion-marquee.colors` (各应用的跑马灯颜色), `.source.claude` (Claude), `.source.antigravity` (Antigravity), `.source.wechat` (微信), `.style.brand` (应用配色), `.style.rainbow` (彩虹), `.style.custom` (自定义颜色), `.wechat` (微信有新消息时提醒), `.wechat-note` (只读取 Dock 图标上的未读数字，不读取消息内容；需要辅助功能权限). Also rename "完成彩虹跑马灯" texts to neutral 完成跑马灯 / "回复完成时播放跑马灯".
5. Show the user preview images of the three palettes, wait for OK, then build + install + verify signing, and report in Chinese.
6. Update CLAUDE.md's marquee section when done.

## Context: Claude Desktop bar (done, dcedaae)
Buttons only: [esc] [Dock] [停止 while generating] [新对话 ⌘N] [搜索 ⌘K] [model name -> model menu via AX] [侧边栏 ⌘\] [设置 ⌘,]. Files in `Pock/UI/TouchBar/ClaudeDesktop/`. Quota / Claude Code cards were dropped by the user. `scripts/install-claude-bridge.sh` is kept only for `--uninstall`.
