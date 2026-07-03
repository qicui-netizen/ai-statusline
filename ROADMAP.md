# Roadmap

AI Statusline is being migrated from the Claude Code specific `claude-code-statusline` project into a general-purpose statusline aggregator for AI tools.

## v0.1 - Migration

- Preserve the existing Claude Code statusline behavior.
- Keep Chinese compact output for quota, model, cost, burn rate, and context usage.
- Keep one-command install and uninstall for Claude Code.
- Leave `qicui-netizen/claude-code-statusline` available as the dedicated backup repository.

## v0.2 - Internal Structure

- Split the current script into adapters and renderers.
- Define a shared intermediate JSON shape for model, quota, usage, and session data.
- Keep `compact-zh` output compatible with the current statusline.

## v0.3 - Codex Adapter

- Add a Codex source for stable local information such as model, workspace, branch, and session state.
- Add token, cost, or quota fields only when a stable source is available.

## v0.3.1 - Live Adapter & VS Code Renderer

- Add a stdin-free `claude-code-live` source for external consumers (the Claude Code
  VS Code extension panel never invokes statusLine, confirmed against extension 2.1.198
  and upstream issues anthropics/claude-code#63135 / #68811 / #70497).
- Rebuild the statusline input from the terminal-session cache
  (`/tmp/ai-statusline-input.json`, freshness- and reset-window-guarded) plus the
  newest transcript under `~/.claude/projects`, then reuse the existing
  `claude-code` and `ccusage` adapters unchanged.
- Ship a zero-dependency VS Code companion extension (`integrations/vscode/`)
  rendering to the native status bar, with `installers/vscode.sh`.
- Prefer a globally installed `ccusage` binary over bunx/npx for speed.

## v0.4 - OpenAI API / ChatGPT Usage

- Add an OpenAI API usage source for daily and monthly cost summaries where available.
- Treat ChatGPT web usage as experimental unless a stable local or official data source exists.

## v1.0 - Stable Plugin Model

- Support multiple sources in one command.
- Support multiple output formats: compact Chinese, compact English, and JSON.
- Document adapter contracts for community contributions.
