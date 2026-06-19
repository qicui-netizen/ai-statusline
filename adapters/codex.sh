#!/bin/bash
# Adapter: codex
#   无 stdin —— 自行读取 ~/.codex 最新会话 JSONL 里的 rate_limits 快照。
#   输出(stdout): 标准化 JSON 片段 —— source / model / quota
#
# Codex 不像 Claude Code 那样把 statusline JSON 喂给脚本，额度信息埋在
# 会话 rollout 文件的 token_count 事件里:
#   .payload.rate_limits.primary   window_minutes=300   -> 5h 窗口
#   .payload.rate_limits.secondary window_minutes=10080 -> 周窗口
# 其值是"上次 API 调用时"的点照；resets_at 为绝对 epoch。
# token/成本暂不稳定，按需求本版只输出额度(5h/周余量)，成本后续再加。
set -uo pipefail
: "${AISL_ROOT:?AISL_ROOT 未设置}"
# shellcheck source=../lib/common.sh
source "$AISL_ROOT/lib/common.sh"

CODEX_HOME="${CODEX_HOME:-$HOME/.codex}"
SESS_DIR="$CODEX_HOME/sessions"

# 在最近修改的若干会话里，找第一条带 rate_limits 的事件（最新即最准）
line=""; model=""
while IFS= read -r f; do
  [[ -z "$f" ]] && continue
  l=$(grep '"rate_limits"' "$f" 2>/dev/null | tail -1)
  if [[ -n "$l" ]]; then
    line="$l"
    model=$(grep -o '"model":"[^"]*"' "$f" 2>/dev/null | tail -1 | sed -E 's/.*"model":"([^"]*)".*/\1/')
    break
  fi
done < <(find "$SESS_DIR" -name 'rollout-*.jsonl' -type f 2>/dev/null | xargs ls -t 2>/dev/null | head -8)

model=$(aisl_strip_model "$model")

ext() { printf '%s' "$line" | jq -r "$1 // empty" 2>/dev/null; }
p_used=""; p_reset=""; p_win=""; s_used=""; s_reset=""; s_win=""
if [[ -n "$line" ]]; then
  p_used=$(ext '.payload.rate_limits.primary.used_percent')
  p_reset=$(ext '.payload.rate_limits.primary.resets_at')
  p_win=$(ext  '.payload.rate_limits.primary.window_minutes')
  s_used=$(ext '.payload.rate_limits.secondary.used_percent')
  s_reset=$(ext '.payload.rate_limits.secondary.resets_at')
  s_win=$(ext  '.payload.rate_limits.secondary.window_minutes')
fi

now=$(date +%s)

# 把过期的 resets_at 滚到下一个窗口边界；若发生滚动说明窗口已重置 -> 余量记 100%
# 回显: "<剩余%> <滚动后的 epoch>"
roll() {
  local used="$1" reset="$2" win_min="$3"
  if [[ -z "$used" || -z "$reset" ]]; then echo " "; return; fi
  local remaining; remaining=$(awk -v u="$used" 'BEGIN{printf "%.0f", 100 - u}')
  if [[ -n "$win_min" && "$win_min" -gt 0 ]]; then
    local step=$(( win_min * 60 ))
    if (( reset < now )); then
      remaining=100
      while (( reset < now )); do reset=$(( reset + step )); done
    fi
  fi
  echo "$remaining $reset"
}

read -r p_remaining p_reset_rolled < <(roll "$p_used" "$p_reset" "$p_win")
read -r s_remaining s_reset_rolled < <(roll "$s_used" "$s_reset" "$s_win")

short_mode="none"; short_remaining=""; short_reset=""
if [[ -n "${p_remaining:-}" ]]; then
  short_mode="quota"; short_remaining="$p_remaining"
  short_reset=$(aisl_fmt_reset_short "$p_reset_rolled")
fi

long_mode="none"; long_remaining=""; long_reset=""
if [[ -n "${s_remaining:-}" ]]; then
  long_mode="quota"; long_remaining="$s_remaining"
  long_reset=$(aisl_fmt_reset "$s_reset_rolled")
fi

jq -n \
  --arg model "$model" \
  --arg sm "$short_mode" --arg sr "$short_remaining" --arg srt "$short_reset" \
  --arg lm "$long_mode"  --arg lr "$long_remaining"  --arg lrt "$long_reset" \
  '{
    source: "codex",
    model: (if $model == "" then null else $model end),
    quota: {
      short_mode: $sm,
      short_remaining_percent: (if $sr  == "" then null else ($sr|tonumber)  end),
      short_reset:             (if $srt == "" then null else $srt end),
      long_mode: $lm,
      long_remaining_percent:  (if $lr  == "" then null else ($lr|tonumber)  end),
      long_reset:              (if $lrt == "" then null else $lrt end)
    }
  }'
