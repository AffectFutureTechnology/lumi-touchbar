# Pock 二次开发与自用构建指南

本分支（`custom`）基于上游 [pock/pock](https://github.com/pock/pock) 与 [pock/now-playing-widget](https://github.com/pock/now-playing-widget) 改造，适配 **macOS 15.4+ / 26.x** 与 **Xcode 26**，并针对个人使用习惯修复了以下问题：

1. **移除已下线的 AppCenter 统计与崩溃上报**：清理 `Podfile` 与源码中所有 `AppCenter` / `Analytics` / `Crashes` 引用。
2. **修复 Now Playing 在 macOS 15.4+ 一直空白的问题**：
   - macOS 15.4 起苹果收紧了私有 `MediaRemote.framework` 读取权限，第三方进程直接调用会返回空。
   - 在 `now-playing-widget` 中引入 [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)（commit `9e9dcbe4f05e322a35e818c256b3e960c3a74f28`），通过 `/usr/bin/perl` 加载内嵌的 `MediaRemoteAdapter.framework` 实时流式获取播放状态与封面，并支持播放/暂停/切歌控制；若未内嵌适配器则自动回退到旧实现。
3. **修复终端 / Vim 下 ESC 键缺失问题**：
   - 新增偏好设置项 `alwaysShowEscapeKey`（`Bool`，默认 `true`），在 Pock Touch Bar 最左侧常驻 `esc` 按钮，点击后通过 `CGEvent` 发送 ESC 按键（`0x35`）。
   - 若想临时关闭常驻 ESC，可在终端运行：
     ```bash
     defaults write com.pigigaldi.pock alwaysShowEscapeKey -bool false
     ```
   - 保护 `TouchBarHelper.hideCloseButtonIfNeeded()`，仅隐藏系统关闭按钮而不误隐藏自定义 `esc` 按钮。
4. **修复 Xcode 26 / PockKit 0.3.1 编译问题**：
   - `Podfile` 中 `PockKit` 改为 HTTPS 拉取，统一 `MACOSX_DEPLOYMENT_TARGET = 10.15` 并关闭 `ENABLE_USER_SCRIPT_SANDBOXING`。
   - 修复 `PockTouchBarController.swift` 中多余的 `event:` 参数。

---

## 目录结构

两个仓库并排放在 `~/.gemini/antigravity/scratch/` 下：

- **主程序**：`~/.gemini/antigravity/scratch/pock`（分支 `custom`，上游 remote 名为 `upstream`）
- **Now Playing 组件**：`~/.gemini/antigravity/scratch/now-playing-widget`（分支 `custom`，上游 remote 名为 `upstream`）
- **组件安装目录**：`~/Library/Application Support/Pock/Widgets/`
- **原组件备份目录**：`~/Library/Application Support/Pock/Widgets-backup/`

---

## 环境与构建命令

### 环境变量（使用系统 Ruby 安装的 CocoaPods 时）

```bash
export PATH="$HOME/.gem/ruby/2.6.0/bin:$PATH"
export LANG=en_US.UTF-8
export RUBYOPT="-rlogger"
```

### 1. 编译主程序 Pock

```bash
cd ~/.gemini/antigravity/scratch/pock
# 若更新了 Podfile，先运行 pod install
xcodebuild \
  -workspace Pock.xcworkspace \
  -scheme Pock \
  -configuration Debug \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY=- \
  DEVELOPMENT_TEAM= \
  ENABLE_USER_SCRIPT_SANDBOXING=NO \
  build
```

编译产物位于：`build/Build/Products/Debug/Pock.app`。

> 如果希望替换 `/Applications/Pock.app`，可将 `-configuration Release` 编译出的 `build/Build/Products/Release/Pock.app` 复制到 `/Applications/`。

### 2. 编译并安装 Now Playing 组件

```bash
cd ~/.gemini/antigravity/scratch/now-playing-widget
./scripts/install.sh
```

脚本会自动完成：
1. 若 `vendor/mediaremote-adapter/build/MediaRemoteAdapter.framework` 不存在，调用 `scripts/build-adapter.sh`（使用 `cmake`）编译适配器。
2. 以 Release 模式编译 `NowPlaying.pock`。
3. 将 `mediaremote-adapter.pl` 与 `MediaRemoteAdapter.framework` 复制到 `NowPlaying.pock/Contents/Resources/MediaRemoteAdapter/` 并进行 ad-hoc 签名。
4. 自动备份旧版 `NowPlaying.pock` 到 `~/Library/Application Support/Pock/Widgets-backup/`，然后安装新版到 `~/Library/Application Support/Pock/Widgets/`。

---

## 关联你自己的 GitHub Fork

两个仓库目前的 `upstream` 指向官方仓库。在 GitHub 上分别 Fork `pock/pock` 和 `pock/now-playing-widget` 后，关联为 `origin` 并推送 `custom` 分支：

```bash
# 主程序
cd ~/.gemini/antigravity/scratch/pock
git remote add origin https://github.com/<你的用户名>/pock.git
git push -u origin custom

# Now Playing 组件
cd ~/.gemini/antigravity/scratch/now-playing-widget
git remote add origin https://github.com/<你的用户名>/now-playing-widget.git
git push -u origin custom
```

---

## 权限与使用注意事项

- **辅助功能权限（Accessibility）**：
  - 点击 Touch Bar 上的 `esc` 键需要授予 Pock「辅助功能」权限：前往 **系统设置 → 隐私与安全性 → 辅助功能**，勾选/添加你编译出来的 `Pock.app`。
  - **注意**：由于本地使用 ad-hoc 签名（`CODE_SIGN_IDENTITY=-`），**每次重新编译 Pock.app 后，系统可能会使旧的辅助功能授权失效**；如发现点击 `esc` 无反应，请在「辅助功能」列表中先移除 Pock 再重新添加并重启 Pock。
- **其他旧组件兼容性**：
  - 主程序通过 CocoaPods 动态链接并内嵌 `PockKit.framework`、`TinyConstraints.framework`、`Magnet.framework`、`Sauce.framework`、`Zip.framework`，与现有 `Dock.pock` 兼容。
  - 若旧版 `ControlCentre.pock` 或 `Esc.pock` 在新系统上加载报 Swift 5.0 符号缺失，可按同样方式克隆对应组件仓库重新编译。
