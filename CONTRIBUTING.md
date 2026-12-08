# 参与 Lumi 流光 / Contributing to Lumi

欢迎一起完善 Lumi！提 Issue、修 Bug、适配新的 AI 应用、补翻译都很好。
Bugs, fixes, support for more AI apps and translations are all welcome.

## 本地编译 / Build locally

需要 macOS 和 Xcode，以及 CocoaPods。/ You need macOS, Xcode and CocoaPods.

```bash
git clone https://github.com/AffectFutureTechnology/lumi-touchbar.git
cd lumi-touchbar
pod install
ALLOW_ADHOC=1 ./scripts/install.sh   # 编译、签名并安装到 /Applications/Lumi.app
```

- 维护者用自制的本地证书签名；你没有这个证书，所以要加 `ALLOW_ADHOC=1` 用 ad-hoc 签名。
  ad-hoc 签名每次重新编译后，macOS 都会要求重新给 Lumi 打开「辅助功能」权限。
  想避免这一点，可以在「钥匙串访问」里自建一个代码签名证书，然后用 `POCK_SIGN_IDENTITY="证书名" ./scripts/install.sh`。
  / Without the maintainer's local certificate, use `ALLOW_ADHOC=1`; macOS then asks for the Accessibility permission again after each build. A self-made code-signing certificate (`POCK_SIGN_IDENTITY="name"`) avoids that.
- 不要去掉 `Podfile` 里的 `use_frameworks!`：第三方 `.pock` 组件依赖动态的 `PockKit.framework`。
  / Keep `use_frameworks!`: third-party `.pock` widgets load `PockKit.framework` dynamically.
- 代码结构和踩过的坑见 [CLAUDE.md](CLAUDE.md)。/ Architecture notes and known pitfalls: [CLAUDE.md](CLAUDE.md).

## 提交改动 / Pull requests

1. Fork 后从 `main` 开分支。/ Fork and branch from `main`.
2. 改动尽量小而集中，一个 PR 做一件事。/ Keep each PR focused.
3. 界面文字请同时更新 `zh-Hans` 和 `en` 的 `Localisations.strings`。/ Update both `zh-Hans` and `en` strings.
4. GitHub Actions 会自动检查能否编译。/ CI checks that the project builds.

## 原则 / Ground rules

- **只读、本地**：Lumi 读取其他应用时只能读屏幕上的按钮标签或本地统计文件，不读聊天内容、凭据或令牌，不联网上传任何东西（见 [PRIVACY.md](PRIVACY.md)）。
  / Read-only and local: never read chat content, credentials or tokens, and never upload anything.
- **不用别家的 Logo**：按钮上用文字或系统 SF Symbols，不要放 Anthropic、OpenAI、Google 等公司的 Logo。
  / No third-party logos; use text or SF Symbols.

## 许可证 / License

Lumi 基于 [Pock](https://github.com/pock/pock)（MIT）。提交即表示你同意以 MIT 许可证发布你的改动。
/ Lumi is based on Pock (MIT); contributions are licensed under the MIT License.
