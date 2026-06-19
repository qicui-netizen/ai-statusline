# ai-statusline

跨 AI 编程工具与大模型服务的**状态栏聚合器**:把模型、上下文、额度、费用、燃烧速率、会话信息统一压缩成一行可读状态栏。

由 [`claude-code-statusline`](https://github.com/qicui-netizen/claude-code-statusline)（Claude Code 中文状态栏，已冻结为 `v0.1.0`）演进而来,抽象成「**采集层 Adapter → 标准化数据层 → 渲染层 Renderer**」三层小框架。Claude Code 是第一个 adapter,后续逐步加 Codex / OpenAI API 等。

```
⚡ 5h剩96% →14:40 | 📅 周剩98% →6/25 20:00 | 🤖 Opus 4.8 | 💰 本次 $2.61 / 今日 $11.18 / 当前段 $5.94 | 🔥 $1.52/小时 | 🧠 74,455 (7%)
```

## 设计:三层

```
原始输入 ──► adapters/<source>.sh ──► 标准化 JSON ──► renderers/<format>.sh ──► 状态栏文本
            (各平台一个)          (统一结构)        (各形态一个)
```

- **采集层 `adapters/`** — 每个来源一个适配器,把平台数据转成统一 JSON。不关心怎么显示。
- **标准化数据层** — 统一结构(见下),渲染层只读它,不关心来源是 Claude 还是 Codex。
- **渲染层 `renderers/`** — 决定怎么显示:中文短行 / 英文短行 / JSON / (未来) tmux、menu bar 等。
- **「有啥显示啥」** — 不假设每个平台都能提供同样字段;缺失的段自动跳过。

### 标准化数据结构

```json
{
  "source": "claude-code",
  "model": "Opus 4.8",
  "quota": {
    "short_mode": "quota",
    "short_remaining_percent": 96,
    "short_reset": "14:40",
    "long_mode": "quota",
    "long_remaining_percent": 98,
    "long_reset": "6/25 20:00"
  },
  "usage": {
    "session_cost": 2.61,
    "today_cost": 11.18,
    "block_cost": 5.94,
    "burn_rate_hour": 1.52,
    "context_tokens": 74455,
    "context_percent": 7
  }
}
```

`*_mode` 取 `quota`(官方额度) / `time`(按时间窗口估算的降级) / `none`。

## 用法

```bash
<官方 statusline JSON> | ai-statusline --source claude-code --format compact-zh
```

| 参数 | 取值 | 默认 |
| --- | --- | --- |
| `--source` | `claude-code` / `codex`（后续 `openai-api`） | `claude-code` |
| `--format` | `compact-zh` / `compact-en` / `json` | `compact-zh` |

来源能力差异（「有啥显示啥」）：

```
claude-code: ⚡ 5h剩96% | 📅 周剩98% | 🤖 Opus 4.8 | 💰 今日$15.62 | 🔥 $6.21/小时 | 🧠 116,527 (12%)
codex:       ⚡ 5h剩41% | 📅 周剩91% | 🤖 gpt-5.5            (额度版；成本/上下文待 token 稳定后再加)
```

> **Codex 来源**无需 stdin，适配器自行读取 `~/.codex/sessions/**/*.jsonl` 里最近一次
> `token_count` 事件的 `rate_limits` 快照（`primary`=5h、`secondary`=周）。快照是上次
> API 调用时的点照；若 `resets_at` 已过期，会判定窗口已重置 → 余量按 100% 并把重置时间滚到下一边界。

调试用 `--format json` 看标准化数据;最近一次输入保存在 `/tmp/ai-statusline-input.json`。

## 安装(Claude Code)

```bash
bash installers/claude-code.sh                 # 默认中文
bash installers/claude-code.sh --format compact-en
```

会备份 `~/.claude/settings.json` 并写入:

```json
{
  "statusLine": {
    "type": "command",
    "command": "/path/to/ai-statusline/bin/ai-statusline --source claude-code --format compact-zh",
    "refreshInterval": 5
  }
}
```

卸载:`bash installers/uninstall.sh`(只移除 `statusLine` 字段)。

## 安装(Codex)

> Codex **没有**自带 statusline 钩子(不像 Claude Code 的 `settings.json → statusLine`),
> 也没有 statusline 子命令——经二进制核验确认。所以 Codex 的额度**只能由外部状态栏消费**,
> 不能注入进 Codex 自身。适配器单次约 40ms,无 Codex/无会话时也优雅返回空,可放心高频刷新。

### 方式一:tmux 一键写入(推荐)

```bash
bash installers/codex-tmux.sh                          # 写入 status-right，中文，30s 刷新
bash installers/codex-tmux.sh --format compact-en --position left --interval 15
bash installers/codex-tmux.sh --remove                 # 卸载
```

会备份 `~/.tmux.conf` 并幂等写入一个托管块(重复运行只替换、不重复追加):

```tmux
# >>> ai-statusline (codex) >>>
set -g status-right "#(/path/to/ai-statusline/bin/ai-statusline --source codex --format compact-zh </dev/null)"
set -g status-interval 30
# <<< ai-statusline (codex) <<<
```

### 方式二:其它外部状态栏

```zsh
# shell 提示符(~/.zshrc 里在 PROMPT 中调用)
codex_quota() { ~/.claude/skills/ai-statusline/bin/ai-statusline --source codex --format compact-zh </dev/null; }

# sketchybar / 菜单栏 / 自定义:用 --format json 自行解析
~/.claude/skills/ai-statusline/bin/ai-statusline --source codex --format json </dev/null
```

> 这印证了本项目的核心设计:**采集层能统一,但「装到哪」每个平台不同**——
> Claude Code 是注入式(`installers/claude-code.sh`),Codex 只能是外部消费(`installers/codex-tmux.sh` 等)。

## 目录结构

```
ai-statusline/
├── bin/ai-statusline          # 调度: 解析参数 → 跑 adapter 合并 JSON → 交给 renderer
├── lib/common.sh              # 公共函数(ccusage 运行器探测 / 日期 / 取整)
├── adapters/
│   ├── claude-code.sh         # 官方 JSON → model + quota(额度,带时间窗口降级)
│   ├── ccusage.sh             # ccusage 文本 → usage(成本/燃烧速率/上下文)
│   └── codex.sh               # ~/.codex 会话 rate_limits → model + quota(5h/周余量)
├── renderers/
│   ├── compact-zh.sh          # 单行中文(与 v0.1.0 输出对齐)
│   ├── compact-en.sh          # 单行英文
│   └── json.sh                # 直出标准化 JSON
├── installers/
│   ├── claude-code.sh         # 注入式: 写入 ~/.claude/settings.json
│   ├── codex-tmux.sh          # 外部式: 幂等写入 ~/.tmux.conf 的 status-right(支持 --remove)
│   └── uninstall.sh           # 移除 Claude Code 的 statusLine
└── README.md / SKILL.md / LICENSE
```

## 依赖

| 依赖 | 必需 | 说明 |
| --- | --- | --- |
| macOS | 是 | 用了 BSD `date -j -r`;Linux 需改 GNU `date -d @epoch` |
| `jq` | 是 | 解析官方 JSON / 构造标准化 JSON |
| `bunx` 或 `npx` | 二选一 | 运行 `ccusage`;优先 bunx,没装 bun 自动回退 npx;都没有则成本字段为空 |
| Claude Code Pro/Max | 推荐 | 官方才下发 `rate_limits`;否则额度回退为"时间窗口剩余比例"估算 |

## 路线图

- `v0.1.0` — Claude Code 专用版冻结点(旧仓库)
- `v0.2.0` — **ai-statusline MVP**:三层框架,Claude Code 等价迁移
- `v0.3.0` — **Codex adapter**(当前):5h / 周额度 + 模型;成本待 token 稳定后再加
- `v0.4.0` — Codex 成本 / 上下文;OpenAI API 成本(`--source openai-api`)
- `v1.0.0` — 插件机制 + 多平台文档稳定

## License

[MIT](./LICENSE)
