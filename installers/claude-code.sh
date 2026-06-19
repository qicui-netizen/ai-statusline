#!/usr/bin/env bash
# ai-statusline —— Claude Code 安装器
#
# 作用：
#   1. 检查依赖（jq 必需；bunx 或 npx 二选一，用于 ccusage）
#   2. 备份现有 ~/.claude/settings.json
#   3. 写入 statusLine，指向 bin/ai-statusline --source claude-code --format <FORMAT>
#
# 用法:
#   bash installers/claude-code.sh [--format compact-zh|compact-en|json]
#
# 卸载:
#   bash installers/uninstall.sh
set -euo pipefail

FORMAT="compact-zh"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --format) FORMAT="$2"; shift 2 ;;
    *) echo "未知参数: $1"; exit 1 ;;
  esac
done

# === 1) 定位 ===
INSTALLER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$INSTALLER_DIR/.." && pwd)"
BIN="$ROOT/bin/ai-statusline"

[[ -f "$BIN" ]] || { echo "❌ 找不到 $BIN"; exit 1; }
chmod +x "$BIN" "$ROOT"/adapters/*.sh "$ROOT"/renderers/*.sh 2>/dev/null || true

# === 2) 依赖 ===
missing=()
command -v jq >/dev/null 2>&1 || missing+=("jq")
command -v bunx >/dev/null 2>&1 || command -v npx >/dev/null 2>&1 \
  || missing+=("bunx 或 npx（二选一，用于 ccusage）")
if (( ${#missing[@]} > 0 )); then
  echo "⚠️  缺少依赖：${missing[*]}"
  echo "    macOS 推荐： brew install jq && brew install node"
  echo "    缺失时状态栏以降级模式运行（成本字段为空）。继续？[y/N] "
  read -r ans
  [[ "$ans" =~ ^[Yy]$ ]] || { echo "已取消"; exit 1; }
fi

# === 3) 备份并写入 ===
SETTINGS="$HOME/.claude/settings.json"
mkdir -p "$(dirname "$SETTINGS")"
if [[ -f "$SETTINGS" ]]; then
  ts=$(date +%Y%m%d-%H%M%S)
  cp "$SETTINGS" "${SETTINGS}.bak-${ts}"
  echo "🗂  已备份 → ${SETTINGS}.bak-${ts}"
else
  echo "{}" > "$SETTINGS"
fi

CMD="$BIN --source claude-code --format $FORMAT"
tmp=$(mktemp)
jq --arg cmd "$CMD" '
  .statusLine = { "type": "command", "command": $cmd, "refreshInterval": 5 }
' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"

echo "✅ 已写入 statusLine → $SETTINGS"
echo "    command = $CMD"
echo "📺 Claude Code 5 秒内刷新；卸载：bash $INSTALLER_DIR/uninstall.sh"
