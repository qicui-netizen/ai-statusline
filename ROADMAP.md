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

## v0.4 - OpenAI API / ChatGPT Usage

- Add an OpenAI API usage source for daily and monthly cost summaries where available.
- Treat ChatGPT web usage as experimental unless a stable local or official data source exists.

## v1.0 - Stable Plugin Model

- Support multiple sources in one command.
- Support multiple output formats: compact Chinese, compact English, and JSON.
- Document adapter contracts for community contributions.
