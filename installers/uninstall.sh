#!/usr/bin/env bash
# ai-statusline —— 卸载：从 ~/.claude/settings.json 移除 statusLine 字段（不删目录）
set -euo pipefail
SETTINGS="$HOME/.claude/settings.json"
[[ -f "$SETTINGS" ]] || { echo "无 settings.json，无需卸载"; exit 0; }
ts=$(date +%Y%m%d-%H%M%S)
cp "$SETTINGS" "${SETTINGS}.bak-${ts}"
tmp=$(mktemp)
jq 'del(.statusLine)' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
echo "✅ 已移除 statusLine（备份 → ${SETTINGS}.bak-${ts}）"
