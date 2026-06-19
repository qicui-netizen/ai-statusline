#!/bin/bash
# Adapter: ccusage
#   输入(stdin): Claude Code 官方 statusline JSON（透传给 ccusage statusline）
#   输出(stdout): 标准化 JSON 片段 —— usage（成本/燃烧速率/上下文）
#
# ccusage statusline 只输出格式化字符串、没有 JSON 模式，故在此解析其文本。
# 解析对象示例：
#   🤖 Opus 4.8 (1M context) | 💰 $0.30 session / $8.23 today / $2.99 block (2h left) | 🔥 $1.71/hr | 🧠 31,271 (3%)
set -uo pipefail
: "${AISL_ROOT:?AISL_ROOT 未设置}"
# shellcheck source=../lib/common.sh
source "$AISL_ROOT/lib/common.sh"

input=$(cat)
raw=$(printf '%s' "$input" | aisl_ccusage statusline "$@" 2>/dev/null)

# ccusage 不可用 / 无输出 -> 输出空 usage，渲染层自动略过这些字段
if [[ -z "$raw" ]]; then
  printf '{"usage":{}}\n'
  exit 0
fi

grab() { printf '%s' "$raw" | grep -oE "$1" | head -1; }
num()  { printf '%s' "$1" | grep -oE '\-?[0-9]+(\.[0-9]+)?' | head -1; }

session=$(num "$(grab '\$-?[0-9.]+ session')")
today=$(num   "$(grab '\$-?[0-9.]+ today')")
block=$(num   "$(grab '\$-?[0-9.]+ block')")
burn=$(num    "$(grab '\$-?[0-9.]+/hr')")

# 上下文：🧠 31,271 (3%)
ctx_chunk=$(grab '🧠[[:space:]]*[0-9,]+[[:space:]]*\([0-9]+%\)')
ctx_tokens=$(printf '%s' "$ctx_chunk" | grep -oE '[0-9,]+' | head -1 | tr -d ',')
ctx_percent=$(printf '%s' "$ctx_chunk" | grep -oE '\([0-9]+%\)' | grep -oE '[0-9]+')

jq -n \
  --arg session "$session" --arg today "$today" --arg block "$block" \
  --arg burn "$burn" --arg ctok "$ctx_tokens" --arg cpct "$ctx_percent" \
  '{
    usage: {
      session_cost:    (if $session == "" then null else ($session|tonumber) end),
      today_cost:      (if $today   == "" then null else ($today|tonumber)   end),
      block_cost:      (if $block   == "" then null else ($block|tonumber)   end),
      burn_rate_hour:  (if $burn    == "" then null else ($burn|tonumber)    end),
      context_tokens:  (if $ctok    == "" then null else ($ctok|tonumber)    end),
      context_percent: (if $cpct    == "" then null else ($cpct|tonumber)    end)
    }
  }'
