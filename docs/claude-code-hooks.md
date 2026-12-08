# 让终端里的 AI 跑完也亮灯 / Glow when a terminal AI finishes

Lumi 注册了 `lumi://glow` 链接。任何能执行命令的地方都能用它触发完成光带：有 Touch Bar 时亮在触控栏四周，没有 Touch Bar 时亮在屏幕边缘（菜单栏 Lumi 图标也会同时变色）。

```
lumi://glow?app=claude&color=FF9500&duration=6
```

| 参数 | 取值 | 默认 |
| --- | --- | --- |
| `app` | `claude` / `antigravity` / `wechat`（用你在 Lumi 里设的颜色）、`rainbow`，或你在 Lumi「自定义应用」里加过的应用的 Bundle ID | 彩虹 |
| `color` | `RRGGBB`，给了就优先用 | — |
| `duration` | 秒，1.5–30 | 6 |

「完成跑马灯」组件关闭、屏幕锁定或你双击 Control 隐藏了 Lumi 时不会亮。

## 命令行

仓库里的 `scripts/lumi-glow` 是个很薄的包装，可以复制到 PATH 里：

```bash
cp scripts/lumi-glow /usr/local/bin/
lumi-glow claude          # 用 Claude 的颜色
lumi-glow - 34C759 3      # 绿色，3 秒
```

不装脚本也行：`open -g "lumi://glow?app=claude"`（`-g` 让 Lumi 留在后台，不抢焦点）。

## Claude Code：回复结束 / 等你确认时亮灯

加到 `~/.claude/settings.json`（已有 `hooks` 的话合并进去）：

```json
{
  "hooks": {
    "Stop": [
      { "hooks": [ { "type": "command", "command": "open -g 'lumi://glow?app=claude'" } ] }
    ],
    "Notification": [
      { "hooks": [ { "type": "command", "command": "open -g 'lumi://glow?color=FFD60A&duration=3'" } ] }
    ]
  }
}
```

- `Stop`：Claude Code 一轮回复结束时触发，用 Claude 配色亮 6 秒。
- `Notification`：Claude Code 需要你确认权限或等你输入时触发，用黄色短亮 3 秒，和「完成」区分开。

## Codex CLI

`~/.codex/config.toml`：

```toml
notify = ["bash", "-c", "open -g 'lumi://glow?color=10A37F'"]
```

Codex 会把一段 JSON 作为最后一个参数传进来，用 `bash -c` 包一层就会被忽略。

## 其他工具

任何支持「任务结束执行命令」的工具（Aider、Cursor 终端、`make`、长时间编译……）都可以接：

```bash
long-running-task; lumi-glow - 0A84FF
```

---

**English, in short:** open `lumi://glow?app=claude|antigravity|wechat|rainbow|<bundle id>&color=RRGGBB&duration=6` (all optional) to play the glow, e.g. from a Claude Code `Stop` / `Notification` hook with `open -g 'lumi://glow?app=claude'`, or from Codex's `notify`. It shows on the Touch Bar, or on the screen edge on Macs without one.
