# STATUS.md — Lumi 流光实时进度与交接单

> 最后更新：2026-12-26（by Antigravity）

## 1. 当前版本与安装状态
- **当前分支**：`custom`（与 `origin/main` 已同步，含共享记忆三件套 + WorkBuddy 双版本 Touch Bar + 4 色流光）
- **本机运行版本**：`/Applications/Lumi.app`（`0.10.0`，Release 通用架构，`Authority=Touch Bar Local Signing`，`flags=0x0(none)`）
- **最新已发布标签**：`v0.10.0`（位于 `30dbefb`）

## 2. 最近刚完成
- **WorkBuddy 双版本独立 Touch Bar**（`958fe0a`）：
  - 国内版（`com.tencent.workbuddy.mac`）：716pt 全宽翡翠绿办公栏（无 `esc`/无 `Dock`），`[● WB 办公] [■ 停止(运行中)] [＋ 新任务] [模式 · 办公] [传文件] [产物 / 侧边栏] [搜索] [设置]`。
  - 国际版（`com.workbuddy.workbuddy-ai`）：716pt 全宽绿白研究/编程栏（无 `esc`/无 `Dock`），`[◈ WB Intl] [■ 停止(运行中)] [＋ 新任务] [模型] [Plan / Craft] [工作区 / 产物] [侧边栏] [设置]`。
  - 双实例只读 AX 服务 `WorkBuddyStatusService.domestic` / `.international` + 快捷键兜底。
- **内置流光色系调整**（`e61f915`）：
  - 移除微信内置色与专属开关（微信仍可通过「＋ 添加应用」添加）。
  - 内置 4 组 AI 流光：Claude 暖橙 / Antigravity Google 四色色带 / WorkBuddy 国内版翡翠绿 / WorkBuddy 国际版绿白分区色带（`banded: true`）。
- **开源主页视觉与发布准备**（`a8bbfe7`）：新版液态玻璃「极光」Hero Banner、Bento 特性总览图、`lumi-glow.gif` 动图、Releases 下载说明。
- **双端共享记忆三件套**：升级为 `AGENTS.md` + `CLAUDE.md`（`@AGENTS.md` / `@STATUS.md`）+ `STATUS.md`。

## 3. 下一步待办（Next）
1. **实机验证 WorkBuddy 按钮**：打开 `WorkBuddy.app` 与 `WorkBuddy AI.app`，核对每个按钮的真实 AX 标签与快捷键，按实际体验微调。
2. **同步推送到 GitHub**：验证无误后将 `custom` 推送至 `origin/main`（如需发新版则同步更新 `README.md` 与 tag）。
3. **修复 GitHub Actions CI 红叉**：查看 Actions `#3`（15m2s）和 `#4`（`v0.10.0`，3s）的具体报错日志，修绿自动出包与 Releases 上传。

## 4. 已知坑与阻塞
- `branding/lumi/glass/` 里 4 张历史 PNG 曾被 OneDrive 释放到云端，导致全盘 `git status` 出现 `fatal: mmap failed: Operation timed out`（在 Finder 右键 `pock` 设为「始终保留在此设备上」可彻底解决）。
- 本机 GitHub PAT 无 `workflow` 权限，无法通过 `git push` 更新 `.github/workflows/build.yml`。
