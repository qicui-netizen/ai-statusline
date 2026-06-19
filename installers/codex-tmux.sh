#!/usr/bin/env bash
# ai-statusline —— 把 Codex 额度状态栏一键写入 tmux
#
# Codex 没有自带 statusline 钩子，只能由外部状态栏消费本工具的输出。
# 本脚本把 `ai-statusline --source codex` 写进 tmux 的 status-right。
#
# 用法:
#   bash installers/codex-tmux.sh [--format compact-zh|compact-en] [--position right|left] [--interval N]
#
# 幂等：重复运行只替换 ai-statusline 托管块，不会重复追加。
# 卸载：bash installers/codex-tmux.sh --remove
set -euo pipefail

FORMAT="compact-zh"
POSITION="right"
INTERVAL="30"
REMOVE=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --format)   FORMAT="$2"; shift 2 ;;
    --position) POSITION="$2"; shift 2 ;;
    --interval) INTERVAL="$2"; shift 2 ;;
    --remove)   REMOVE=1; shift ;;
    *) echo "未知参数: $1"; exit 1 ;;
  esac
done

INSTALLER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$INSTALLER_DIR/.." && pwd)"
BIN="$ROOT/bin/ai-statusline"
[[ -f "$BIN" ]] || { echo "❌ 找不到 $BIN"; exit 1; }

CONF="$HOME/.tmux.conf"
BEGIN="# >>> ai-statusline (codex) >>>"
END="# <<< ai-statusline (codex) <<<"

# 删除已有托管块（用 awk，跨平台）
strip_block() {
  [[ -f "$CONF" ]] || { :; return; }
  awk -v b="$BEGIN" -v e="$END" '
    $0==b {skip=1} skip==1 {if ($0==e) skip=0; next} {print}
  ' "$CONF"
}

# 备份
backup() {
  [[ -f "$CONF" ]] || return 0
  local ts; ts=$(date +%Y%m%d-%H%M%S)
  cp "$CONF" "${CONF}.bak-${ts}"
  echo "🗂  已备份 → ${CONF}.bak-${ts}"
}

if (( REMOVE )); then
  if [[ -f "$CONF" ]] && grep -qF "$BEGIN" "$CONF"; then
    backup
    tmp=$(mktemp); strip_block > "$tmp"; mv "$tmp" "$CONF"
    echo "✅ 已从 $CONF 移除 ai-statusline 托管块"
  else
    echo "（$CONF 无 ai-statusline 托管块，无需卸载）"
  fi
  command -v tmux >/dev/null 2>&1 && tmux info >/dev/null 2>&1 && tmux source-file "$CONF" 2>/dev/null && echo "🔄 已重载 tmux"
  exit 0
fi

command -v tmux >/dev/null 2>&1 || \
  echo "⚠️  未检测到 tmux（brew install tmux）。配置仍会写入，装好 tmux 即生效。"

CMD="$BIN --source codex --format $FORMAT </dev/null"
case "$POSITION" in
  right) SETOPT="set -g status-right \"#($CMD)\"" ;;
  left)  SETOPT="set -g status-left \"#($CMD)\"; set -g status-left-length 120" ;;
  *) echo "❌ --position 只能是 right 或 left"; exit 1 ;;
esac

backup
tmp=$(mktemp)
strip_block > "$tmp"            # 去掉旧块（若有）
{
  echo "$BEGIN"
  echo "$SETOPT"
  echo "set -g status-interval $INTERVAL"
  echo "$END"
} >> "$tmp"
mv "$tmp" "$CONF"

echo "✅ 已写入 tmux 状态栏 → $CONF"
echo "    位置=$POSITION  格式=$FORMAT  刷新=${INTERVAL}s"
echo "    命令: $CMD"

if command -v tmux >/dev/null 2>&1 && tmux info >/dev/null 2>&1; then
  tmux source-file "$CONF" 2>/dev/null && echo "🔄 已重载当前 tmux 会话"
else
  echo "📺 下次启动 tmux 即生效（或在 tmux 内执行: tmux source-file ~/.tmux.conf）"
fi
echo "    卸载：bash $INSTALLER_DIR/codex-tmux.sh --remove"
