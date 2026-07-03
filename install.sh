#!/usr/bin/env bash
# ai-statusline 一键安装器
#
# 用法(任选):
#   curl -fsSL https://raw.githubusercontent.com/qicui-netizen/ai-statusline/main/install.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/qicui-netizen/ai-statusline/main/install.sh | bash -s -- --target vscode
#   curl -fsSL https://raw.githubusercontent.com/qicui-netizen/ai-statusline/main/install.sh | bash -s -- --target codex-tmux --format compact-en
#
# 参数:
#   --target claude-code|vscode|codex-tmux   装到哪(默认 claude-code)
#   --dir <path>                             克隆/更新位置(默认 ~/.claude/skills/ai-statusline,可用 AISL_HOME 覆写)
#   其余参数原样透传给对应 installers/<target>.sh(如 --format compact-en)
set -euo pipefail

REPO_URL="https://github.com/qicui-netizen/ai-statusline.git"
DEST="${AISL_HOME:-$HOME/.claude/skills/ai-statusline}"
TARGET="claude-code"
PASS_ARGS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target) TARGET="${2:?--target 缺少取值}"; shift 2 ;;
    --dir)    DEST="${2:?--dir 缺少取值}"; shift 2 ;;
    -h|--help)
      sed -n '2,13p' "$0" 2>/dev/null || true
      exit 0 ;;
    *) PASS_ARGS+=("$1"); shift ;;
  esac
done

case "$TARGET" in
  claude-code|vscode|codex-tmux) ;;
  *) echo "❌ 未知 --target: $TARGET(可选 claude-code / vscode / codex-tmux)"; exit 1 ;;
esac

command -v git >/dev/null 2>&1 || { echo "❌ 需要 git(macOS: xcode-select --install)"; exit 1; }

# === 1) 获取/更新代码 ===
if [[ -d "$DEST/.git" ]]; then
  echo "▸ 已存在 $DEST,拉取更新 …"
  git -C "$DEST" pull --ff-only || echo "⚠️  更新失败(本地有改动?),用现有版本继续"
elif [[ -e "$DEST" ]]; then
  echo "❌ $DEST 已存在但不是 git 仓库,请换个位置: --dir <path>"; exit 1
else
  echo "▸ 克隆到 $DEST …"
  git clone --depth 1 "$REPO_URL" "$DEST"
fi

# === 2) 调对应安装器 ===
INSTALLER="$DEST/installers/$TARGET.sh"
[[ -f "$INSTALLER" ]] || { echo "❌ 找不到 $INSTALLER"; exit 1; }

# curl | bash 时 stdin 是脚本管道,安装器内的交互确认要改从终端读
# (-r /dev/tty 不够:无控制终端时权限可读但打开报 Device not configured,须真实试开)
if [[ -t 0 ]]; then
  bash "$INSTALLER" ${PASS_ARGS[@]+"${PASS_ARGS[@]}"}
elif ( : </dev/tty ) 2>/dev/null; then
  bash "$INSTALLER" ${PASS_ARGS[@]+"${PASS_ARGS[@]}"} </dev/tty
else
  bash "$INSTALLER" ${PASS_ARGS[@]+"${PASS_ARGS[@]}"} </dev/null
fi
