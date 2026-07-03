# AI Statusline for VS Code

把 [ai-statusline](https://github.com/qicui-netizen/ai-statusline) 聚合的 Claude Code
额度 / 成本 / 上下文信息渲染到 **VS Code 底部状态栏**。

无论你用 Claude Code 扩展面板聊天,还是在集成终端跑 CLI,状态栏都持续可见——
这是官方扩展面板不渲染 statusLine(anthropics/claude-code#63135)情况下的稳定替代方案。

```
⚡70%  📅93%  🤖Fable 5  💰$66.51  🔥$24.46/h  🧠11%
```

- **⚡ / 📅** 5h 与周额度剩余(`≈` 前缀 = 缓存过期后的时间估算,非真实额度)
- **💰** 今日成本(悬停可见 本次会话 / 今日 / 当前段 明细)
- **🔥** 燃烧速率;**🧠** 上下文占用
- 悬停显示完整明细表,点击立即刷新

## 安装

```bash
bash ~/.claude/skills/ai-statusline/installers/vscode.sh
```

装完后重载 VS Code 窗口(⌘⇧P → `Reload Window`)。

## 配置(settings.json)

| 键 | 默认 | 说明 |
|---|---|---|
| `aiStatusline.binPath` | `~/.claude/skills/ai-statusline/bin/ai-statusline` | 聚合器路径 |
| `aiStatusline.source` | `claude-code-live` | 采集来源(`--source`) |
| `aiStatusline.intervalSeconds` | `20` | 刷新间隔,最小 10 |

## 数据从哪来

扩展每隔 N 秒执行 `ai-statusline --source claude-code-live --format json`:

- **额度(⚡/📅)**:终端 CLI 会话刷新 statusline 时写入的官方 rate_limits 缓存
  (`/tmp/ai-statusline-input.json`);缓存超龄或窗口已重置则降级为时间估算(`≈`)。
- **成本/上下文**:按 mtime 定位 `~/.claude/projects` 里最新会话 transcript,
  合成输入喂给 ccusage 计算——纯本地,零 API 调用。

限制:真实额度百分比只在最近开过终端 CLI 会话时可用(纯面板使用时为 `≈` 估算);
多会话并发时"本次会话"取最近写盘的那个会话。
