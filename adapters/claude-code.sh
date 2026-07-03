#!/bin/bash
# Adapter: claude-code
#   输入(stdin): Claude Code 官方 statusline JSON
#   输出(stdout): 标准化 JSON 片段 —— source / model / quota
#
# 额度优先取官方 rate_limits；缺失时回退到"基于时间窗口剩余比例"的估算
# （与冻结版 v0.1.0 的降级逻辑保持一致）。
set -uo pipefail
: "${AISL_ROOT:?AISL_ROOT 未设置}"
# shellcheck source=../lib/common.sh
source "$AISL_ROOT/lib/common.sh"

input=$(cat)

have_jq=0
command -v jq >/dev/null 2>&1 && have_jq=1

model=""
five_used=""; five_reset_epoch=""
week_used=""; week_reset_epoch=""

if [[ $have_jq -eq 1 ]]; then
  model=$(printf '%s' "$input" | jq -r '.model.display_name // empty' 2>/dev/null)

  five_used=$(printf '%s' "$input" | jq -r '
    .rate_limits.five_hour.used_percentage //
    .rate_limits.five_hour_window.used_percentage // empty' 2>/dev/null)
  five_reset_epoch=$(printf '%s' "$input" | jq -r '
    .rate_limits.five_hour.resets_at //
    .rate_limits.five_hour_window.resets_at // empty' 2>/dev/null)

  week_used=$(printf '%s' "$input" | jq -r '
    .rate_limits.seven_day.used_percentage //
    .rate_limits.weekly.used_percentage //
    .rate_limits.week.used_percentage // empty' 2>/dev/null)
  week_reset_epoch=$(printf '%s' "$input" | jq -r '
    .rate_limits.seven_day.resets_at //
    .rate_limits.weekly.resets_at //
    .rate_limits.week.resets_at // empty' 2>/dev/null)
fi

model=$(aisl_strip_model "$model")

# --- 5 小时窗口 ---
short_mode="none"; short_remaining=""; short_reset=""
if [[ -n "$five_used" && "$five_used" != "null" ]]; then
  short_mode="quota"
  short_remaining=$(awk -v u="$five_used" 'BEGIN{printf "%.0f", 100 - u}')
  short_reset=$(aisl_fmt_reset_short "$five_reset_epoch")
else
  # 回退：当前 5h 活动段的"时间剩余比例"(blocks 扫描重,走 memoize 缓存)
  block_json=$(aisl_ccusage_blocks_cached)
  if [[ -n "$block_json" ]]; then
    endIso=$(printf '%s' "$block_json"   | jq -r '.blocks[0].endTime   // empty' 2>/dev/null)
    startIso=$(printf '%s' "$block_json" | jq -r '.blocks[0].startTime // empty' 2>/dev/null)
    if [[ -n "$endIso" && -n "$startIso" ]]; then
      end_epoch=$(date -u -j -f "%Y-%m-%dT%H:%M:%S" "${endIso%.*}" +%s 2>/dev/null)
      start_epoch=$(date -u -j -f "%Y-%m-%dT%H:%M:%S" "${startIso%.*}" +%s 2>/dev/null)
      now_epoch=$(date +%s)
      if [[ -n "$end_epoch" && -n "$start_epoch" ]]; then
        total=$((end_epoch - start_epoch))
        remaining=$((end_epoch - now_epoch))
        (( remaining < 0 )) && remaining=0
        pct=0; (( total > 0 )) && pct=$((remaining * 100 / total))
        short_mode="time"
        short_remaining="$pct"
        short_reset=$(date -j -r "$end_epoch" "+%H:%M" 2>/dev/null)
      fi
    fi
  fi
fi

# --- 周窗口 ---
long_mode="none"; long_remaining=""; long_reset=""
if [[ -n "$week_used" && "$week_used" != "null" ]]; then
  long_mode="quota"
  long_remaining=$(awk -v u="$week_used" 'BEGIN{printf "%.0f", 100 - u}')
  long_reset=$(aisl_fmt_reset "$week_reset_epoch")
else
  # 回退：本周时间剩余比例（周一 ~ 下周一）
  weekday=$(date +%u)
  today_str=$(date "+%Y-%m-%d")
  today_start=$(date -j -f "%Y-%m-%d %H:%M:%S" "${today_str} 00:00:00" +%s)
  monday_start=$(( today_start - (weekday - 1) * 86400 ))
  week_end=$(( monday_start + 7 * 86400 ))
  now_epoch=$(date +%s)
  week_remaining=$(( week_end - now_epoch ))
  (( week_remaining < 0 )) && week_remaining=0
  long_mode="time"
  long_remaining=$(( week_remaining * 100 / (7 * 86400) ))
  long_reset=""
fi

# --- 输出标准化 JSON 片段 ---
jq -n \
  --arg model "$model" \
  --arg sm "$short_mode" --arg sr "$short_remaining" --arg srt "$short_reset" \
  --arg lm "$long_mode"  --arg lr "$long_remaining"  --arg lrt "$long_reset" \
  '{
    source: "claude-code",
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
