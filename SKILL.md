---
name: ai-statusline
description: 跨 AI 工具的状态栏聚合器 — 采集层 Adapter / 标准化数据 / 渲染层 Renderer 三层框架，统一显示模型、上下文、额度、费用、燃烧速率、会话信息。Claude Code 为首个 adapter，可中文/英文/JSON 渲染。
version: 0.3.1
authors:
  - qi
---

## 概述

`ai-statusline` 把某个 AI 工具的运行状态压缩成一行状态栏。架构分三层:

```
原始输入 → adapters/<source> → 标准化 JSON → renderers/<format> → 状态栏文本
```

由 `claude-code-statusline`(已冻结 v0.1.0)演进而来。Claude Code 是第一个 adapter,输出与冻结版逐字节对齐。

```
⚡ 5h剩96% →14:40 | 📅 周剩98% →6/25 20:00 | 🤖 Opus 4.8 | 💰 本次 $2.61 / 今日 $11.18 / 当前段 $5.94 | 🔥 $1.52/小时 | 🧠 74,455 (7%)
```

## 何时使用本 skill

- 用户想查看 / 配置 / 调试 AI 工具的状态栏(额度、费用、上下文、模型)
- 用户想新增一个采集来源(Codex / OpenAI API 等)或一种渲染形态(英文 / JSON / tmux)
- 用户提到 "ai-statusline" / "状态栏聚合器" / 从 claude-code-statusline 升级

## 用法

```bash
<官方 statusline JSON> | bin/ai-statusline --source claude-code --format compact-zh
```

- `--source`:`claude-code`(默认) / `claude-code-live` / `codex`。后续扩展 `openai-api`。
- `--format`:`compact-zh`(默认) / `compact-en` / `json`。

`codex` 来源无需 stdin,自读 `~/.codex/sessions` 最新 `rate_limits` 快照,当前只出 5h/周额度 + 模型(token 不稳,成本后续再加);快照过期会按窗口滚动、余量记 100%。

`claude-code-live` 来源同样无需 stdin(`</dev/null` 调用),为 VS Code 扩展等外部轮询设计:额度读 `/tmp/ai-statusline-input.json` 缓存(默认 900s 超龄或 `resets_at` 已过期则丢弃该窗口 → 时间估算降级),会话按 `~/.claude/projects/<项目>/<会话id>.jsonl` 最新 mtime 定位(限两层,避开 subagents 嵌套 jsonl),重建输入后内部复用 `claude-code` + `ccusage` 两个 adapter;缓存与当前会话相同时还透传官方 cost/context_window,输出与终端状态栏逐字节一致;缓存超过 `AISL_LIVE_FRESH_AGE`(默认 120s)时输出附 `quota.stale_seconds`,VS Code 渲染端据此加 ≈ 标记。时间估算回退用的 `ccusage blocks` 按区块端点 memoize(默认 600s,命中 ~16ms)。环境变量:`AISL_LIVE_CACHE` / `AISL_LIVE_CACHE_MAX_AGE` / `AISL_LIVE_FRESH_AGE` / `AISL_LIVE_PROJECTS_DIR` / `AISL_BLOCKS_CACHE` / `AISL_BLOCKS_CACHE_TTL`。

安装(注入式,Claude Code 有 statusLine 钩子):`bash installers/claude-code.sh [--format ...]` → 写入 settings.json;卸载 `bash installers/uninstall.sh`。

安装(外部式,Codex 无 statusline 钩子,只能由外部状态栏消费):`bash installers/codex-tmux.sh [--format ... --position right|left --interval N]` → 幂等写入 `~/.tmux.conf`;卸载 `bash installers/codex-tmux.sh --remove`。其它状态栏(shell 提示符 / sketchybar)直接调 `ai-statusline --source codex --format json </dev/null`。

安装(VS Code 底部状态栏,因官方扩展面板不渲染 statusLine):`bash installers/vscode.sh` → 打包 `integrations/vscode` 为 vsix 装进 VS Code(自动避开 PATH 上被 Trae 等分身占用的 `code`),重载窗口生效;扩展每 20s 调 `claude-code-live` 源,配置项 `aiStatusline.binPath/source/intervalSeconds`。

## 扩展指南(给后续迭代)

**加一个采集来源** → 在 `adapters/` 新增 `<name>.sh`:读输入,输出标准化 JSON 片段(`source` / `model` / `quota` / `usage` 的子集即可,缺啥不输出啥)。再在 `bin/ai-statusline` 的 `case "$source"` 里登记要跑哪些 adapter。

**加一种渲染** → 在 `renderers/` 新增 `<name>.sh`:从 stdin 读标准化 JSON,输出目标文本。空字段必须自动跳过(「有啥显示啥」)。

**标准化数据结构**见 README;关键约定:adapter 用 jq 构造时,空值要写成 `null`(不能用 `select` 产生 empty,否则整个对象会消失)。

## 依赖

- macOS(BSD `date -j -r`);`jq` 必需;跑 ccusage 优先全局 `ccusage` 二进制(最快),其次 `bunx`,再回退 `npx`。
- Claude Code Pro/Max 订阅才下发 `rate_limits`;否则额度回退为"时间窗口剩余比例"估算。

## 路线图

`v0.2.0` 三层框架 + Claude Code 等价迁移 → `v0.3.0` Codex adapter(5h/周额度 + 模型) → `v0.3.1`(当前)claude-code-live 无 stdin 采集 + VS Code 扩展渲染端 → `v0.4.0` Codex 成本/上下文 + OpenAI API 成本 → `v1.0.0` 插件机制。
