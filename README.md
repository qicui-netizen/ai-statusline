# ai-statusline

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)
![Platform](https://img.shields.io/badge/platform-macOS-blue)
![Shell](https://img.shields.io/badge/shell-bash-lightgrey)

跨 AI 编程工具与大模型服务的**状态栏聚合器**:把模型、上下文、额度、费用、燃烧速率、会话信息统一压缩成一行可读状态栏。

*Universal AI statusline aggregator — one line showing model / context window / quota / cost / burn rate across Claude Code, Codex, and more.*

由 [`claude-code-statusline`](https://github.com/qicui-netizen/claude-code-statusline)（Claude Code 中文状态栏，已冻结为 `v0.1.0`）演进而来,抽象成「**采集层 Adapter → 标准化数据层 → 渲染层 Renderer**」三层小框架。Claude Code 是第一个 adapter,后续逐步加 Codex / OpenAI API 等。

```
⚡ 5h剩96% →14:40 | 📅 周剩98% →6/25 20:00 | 🤖 Opus 4.8 | 💰 本次 $2.61 / 今日 $11.18 / 当前段 $5.94 | 🔥 $1.52/小时 | 🧠 74,455 (7%)
```

> 图例:⚡ = 5 小时滚动额度窗口 · 📅 = 每周额度 · 「当前段」= ccusage 的 5 小时计费区块 · 🧠 = 上下文占用。哪个字段拿不到就自动省略哪段。

## 快速安装

一行命令,默认装 **Claude Code 状态栏**(代码克隆到 `~/.claude/skills/ai-statusline`,重复运行=更新):

```bash
curl -fsSL https://raw.githubusercontent.com/qicui-netizen/ai-statusline/main/install.sh | bash
```

其它安装目标:

```bash
# VS Code 底部状态栏(Claude Code 扩展面板也能看到额度)
curl -fsSL https://raw.githubusercontent.com/qicui-netizen/ai-statusline/main/install.sh | bash -s -- --target vscode

# Codex 额度(写入 tmux status-right)
curl -fsSL https://raw.githubusercontent.com/qicui-netizen/ai-statusline/main/install.sh | bash -s -- --target codex-tmux

# 附加参数原样透传给对应安装器,如英文渲染:
curl -fsSL https://raw.githubusercontent.com/qicui-netizen/ai-statusline/main/install.sh | bash -s -- --format compact-en
```

不喜欢 `curl | bash` 就手动装,效果完全一样:

```bash
git clone https://github.com/qicui-netizen/ai-statusline.git ~/.claude/skills/ai-statusline
bash ~/.claude/skills/ai-statusline/installers/claude-code.sh   # 或 vscode.sh / codex-tmux.sh
```

**装好后怎么确认**:重新打开(或新建)一个 Claude Code 会话,底部出现本页开头那样的状态栏即成功;个别字段缺失是正常降级(见[依赖](#依赖))。也可不进 Claude Code 直接自测一行:

```bash
~/.claude/skills/ai-statusline/bin/ai-statusline --source claude-code-live --format compact-zh </dev/null
```

卸载:Claude Code `bash installers/uninstall.sh` · tmux `bash installers/codex-tmux.sh --remove` · VS Code `code --uninstall-extension qicui.ai-statusline`。

> 依赖:macOS + `jq`(`brew install jq`);成本/上下文字段需要 [ccusage](https://github.com/ryoppippi/ccusage)(`npm i -g ccusage`,没有 npm 先 `brew install node`;不装则这些字段留空,其余照常)。详见[依赖](#依赖)。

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
| `--source` | `claude-code` / `claude-code-live` / `codex`（后续 `openai-api`） | `claude-code` |
| `--format` | `compact-zh` / `compact-en` / `json` | `compact-zh` |

来源能力差异（「有啥显示啥」）：

```
claude-code:      ⚡ 5h剩96% | 📅 周剩98% | 🤖 Opus 4.8 | 💰 今日$15.62 | 🔥 $6.21/小时 | 🧠 116,527 (12%)
claude-code-live: 同上,但无需 stdin(供 VS Code 扩展等外部轮询;缓存过期时额度降级为 ⏰ 时间估算)
codex:            ⚡ 5h剩41% | 📅 周剩91% | 🤖 gpt-5.5      (额度版；成本/上下文待 token 稳定后再加)
```

> **claude-code-live 来源**为无 stdin 场景设计——VS Code 扩展面板等 SDK 会话不会触发
> statusLine 钩子,拿不到官方 JSON。它自行重建输入:额度读终端会话写下的
> `/tmp/ai-statusline-input.json` 缓存(超龄/窗口已重置则按时间估算降级;缓存超过
> `AISL_LIVE_FRESH_AGE`(默认 120s)时输出附 `quota.stale_seconds`,VS Code 扩展渲染端据此
> 加 ≈ 标记、内置 compact-* 渲染器暂不显示),
> 会话定位按 `~/.claude/projects` 最新 transcript,成本/上下文由 ccusage 本地计算,然后
> 内部复用 `claude-code` + `ccusage` 两个 adapter。缓存与当前会话一致时输出与终端状态栏
> 逐字节相同。时间估算用到的 `ccusage blocks` 全量扫描较重,结果按区块端点 memoize
> (`AISL_BLOCKS_CACHE` / `AISL_BLOCKS_CACHE_TTL`,默认 600s),轮询命中仅 ~16ms。

> **Codex 来源**无需 stdin，适配器自行读取 `~/.codex/sessions/**/rollout-*.jsonl`（最近若干个会话文件）里最近一次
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

## 安装(VS Code 扩展渲染端)

> Claude Code 的 **VS Code 扩展面板不执行也不渲染 statusLine**(官方
> anthropics/claude-code#63135 等长期未排期;本地对 2.1.198 扩展二进制取证确认),
> 且 VS Code 不允许第三方注入别家扩展的 webview。所以面板场景走外部消费:
> 一个零依赖的 companion 扩展把状态栏渲染到 **VS Code 底部状态栏**,面板/终端会话通吃。

```bash
bash installers/vscode.sh    # 打包 integrations/vscode 为 vsix 并安装,重载窗口生效
```

- 状态栏形如 `⚡70%  📅93%  🤖Fable 5  💰$66.51  🔥$24.46/h  🧠11%`,悬停出明细表,点击立即刷新
- 每 20s(可配 `aiStatusline.intervalSeconds`,最小 10)执行
  `ai-statusline --source claude-code-live --format json`,纯本地零 API 调用
- `≈` 前缀 = 额度缓存过期后的时间估算;开着任一终端 CLI 会话时始终为真实额度
- 详见 [`integrations/vscode/README.md`](./integrations/vscode/README.md)

## 目录结构

```
ai-statusline/
├── install.sh                 # 一键安装入口(curl | bash,克隆/更新后调对应 installer)
├── bin/ai-statusline          # 调度: 解析参数 → 跑 adapter 合并 JSON → 交给 renderer
├── lib/common.sh              # 公共函数(ccusage 运行器探测 / 日期 / 取整)
├── adapters/
│   ├── claude-code.sh         # 官方 JSON → model + quota(额度,带时间窗口降级)
│   ├── claude-code-live.sh    # 无 stdin 实时采集: 重建输入后复用 claude-code + ccusage
│   ├── ccusage.sh             # ccusage 文本 → usage(成本/燃烧速率/上下文)
│   └── codex.sh               # ~/.codex 会话 rate_limits → model + quota(5h/周余量)
├── renderers/
│   ├── compact-zh.sh          # 单行中文(与 v0.1.0 输出对齐)
│   ├── compact-en.sh          # 单行英文
│   └── json.sh                # 直出标准化 JSON
├── integrations/
│   └── vscode/                # VS Code 扩展渲染端(底部状态栏,轮询 claude-code-live)
├── installers/
│   ├── claude-code.sh         # 注入式: 写入 ~/.claude/settings.json
│   ├── codex-tmux.sh          # 外部式: 幂等写入 ~/.tmux.conf 的 status-right(支持 --remove)
│   ├── vscode.sh              # 外部式: 打包 integrations/vscode 为 vsix 并安装
│   └── uninstall.sh           # 移除 Claude Code 的 statusLine
└── README.md / SKILL.md / ROADMAP.md / LICENSE
```

## 依赖

| 依赖 | 必需 | 说明 |
| --- | --- | --- |
| macOS | 是 | 用了 BSD `date -j -r`;Linux 需改 GNU `date -d @epoch` |
| Claude Code | claude-code / vscode 目标需要 | 状态栏注入依赖官方 `statusLine` 钩子;codex 目标不需要 |
| `jq` | 是 | 解析官方 JSON / 构造标准化 JSON |
| `ccusage` / `bunx` / `npx` | 三选一 | 优先全局 `ccusage`(最快,`npm i -g ccusage`),其次 bunx,再回退 npx;都没有则成本字段为空 |
| Claude Code Pro/Max | 推荐 | 官方才下发 `rate_limits`(随 statusLine JSON 一起下发的额度快照);否则额度回退为"时间窗口剩余比例"估算 |

## 路线图

- `v0.1.0` — Claude Code 专用版冻结点(旧仓库)
- `v0.2.0` — **ai-statusline MVP**:三层框架,Claude Code 等价迁移
- `v0.3.0` — **Codex adapter**:5h / 周额度 + 模型;成本待 token 稳定后再加
- `v0.3.1` — **claude-code-live 无 stdin 采集 + VS Code 扩展渲染端**(当前)
- `v0.4.0` — Codex 成本 / 上下文;OpenAI API 成本(`--source openai-api`)
- `v1.0.0` — 插件机制 + 多平台文档稳定

## 反馈与贡献

遇到问题或想支持新的平台/渲染形态,欢迎提 [Issue](https://github.com/qicui-netizen/ai-statusline/issues) 或 PR。三层架构让扩展很轻:加一个平台 = 写一个 `adapters/<source>.sh`,加一种显示 = 写一个 `renderers/<format>.sh`,互不影响。

## License

[MIT](./LICENSE)
