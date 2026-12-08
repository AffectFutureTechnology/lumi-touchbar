# 隐私说明 / Privacy

**简体中文**

Lumi 不联网、不收集也不上传任何数据，没有统计、遥测或崩溃上报（上游 Pock 的 AppCenter 已移除，更新检查也已关闭）。

Lumi 在本机读取的东西只有这些，全部只读：

| 来源 | 读什么 | 为什么 |
| --- | --- | --- |
| Claude 桌面端（辅助功能 API） | 屏幕上按钮的文字标签，例如「停止」「模型：Opus」 | 判断是否在生成、显示模型名、按按钮 |
| Dock（辅助功能 API） | 你选中的应用图标上的未读数字 | 微信 / 自定义应用的新消息提醒（默认关闭） |
| Antigravity Context Viewer 写的本地统计 JSON | 用量百分比、重置时间、token 数和费用 | Antigravity 面板 |

Lumi 不读取聊天内容、文件、Cookie、密码或令牌，也不修改其他应用。
`lumi://glow` 链接只会播放一段光带。导出的预设文件只含 Lumi 自己的设置，不含第三方组件的设置。

**English**

Lumi makes no network requests and collects or uploads nothing: no analytics, telemetry or crash reporting (upstream Pock's AppCenter was removed and update checks are off).
It reads, read-only, only on-screen button labels of Claude Desktop and Dock badge numbers through the Accessibility API, and the local usage-stats JSON written by Antigravity Context Viewer. It never reads chat text, files, cookies, passwords or tokens, and never modifies other apps. The `lumi://glow` URL only plays a glow; exported presets contain only Lumi's own settings.
