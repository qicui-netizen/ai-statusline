#!/bin/bash
# Renderer: compact-zh —— 单行中文状态栏（与冻结版 v0.1.0 输出对齐）
#   输入(stdin): 标准化 JSON
#   输出(stdout): 一行文本
#   形如: ⚡ 5h剩98% →14:40 | 📅 周剩98% →6/25 20:00 | 🤖 Opus 4.8 | 💰 本次 $0.40 / 今日 $8.31 / 当前段 $3.07 | 🔥 $1.69/小时 | 🧠 33,345 (3%)
set -uo pipefail

j=$(cat)
get() { printf '%s' "$j" | jq -r "$1 // empty" 2>/dev/null; }

# 千分位
commafmt() { awk -v n="$1" 'function c(x,  s,o){s=sprintf("%d",x);while(length(s)>3){o=","substr(s,length(s)-2)o;s=substr(s,1,length(s)-3)}return s o} BEGIN{printf "%s", c(n)}'; }
money()    { awk -v x="$1" 'BEGIN{printf "%.2f", x}'; }

model=$(get '.model')
sm=$(get '.quota.short_mode');  sr=$(get '.quota.short_remaining_percent');  srt=$(get '.quota.short_reset')
lm=$(get '.quota.long_mode');   lr=$(get '.quota.long_remaining_percent');   lrt=$(get '.quota.long_reset')
session=$(get '.usage.session_cost'); today=$(get '.usage.today_cost'); block=$(get '.usage.block_cost')
burn=$(get '.usage.burn_rate_hour'); ctok=$(get '.usage.context_tokens'); cpct=$(get '.usage.context_percent')

# --- 5h 段 ---
five_str=""
case "$sm" in
  quota) five_str="⚡ 5h剩${sr}%"; [[ -n "$srt" ]] && five_str="${five_str} →${srt}" ;;
  time)  if [[ -n "$sr" ]]; then five_str="⏰ 段剩${sr}%时"; [[ -n "$srt" ]] && five_str="${five_str} (重置${srt})"; else five_str="⏰ 无活动段"; fi ;;
  *)     five_str="⏰ 无活动段" ;;
esac

# --- 周段 ---
week_str=""
case "$lm" in
  quota) week_str="📅 周剩${lr}%"; [[ -n "$lrt" ]] && week_str="${week_str} →${lrt}" ;;
  time)  [[ -n "$lr" ]] && week_str="📅 周剩${lr}%时" ;;
esac

# --- 模型 ---
model_str=""; [[ -n "$model" ]] && model_str="🤖 ${model}"

# --- 成本 ---
cost_parts=()
[[ -n "$session" ]] && cost_parts+=("本次 \$$(money "$session")")
[[ -n "$today"   ]] && cost_parts+=("今日 \$$(money "$today")")
[[ -n "$block"   ]] && cost_parts+=("当前段 \$$(money "$block")")
cost_str=""
if (( ${#cost_parts[@]} > 0 )); then
  cost_str="💰 ${cost_parts[0]}"
  for ((i=1; i<${#cost_parts[@]}; i++)); do cost_str="${cost_str} / ${cost_parts[$i]}"; done
fi

# --- 燃烧速率 ---
burn_str=""; [[ -n "$burn" ]] && burn_str="🔥 \$$(money "$burn")/小时"

# --- 上下文 ---
ctx_str=""; [[ -n "$ctok" ]] && ctx_str="🧠 $(commafmt "$ctok") (${cpct}%)"

# --- 拼接（空段自动跳过）---
out=""
for seg in "$five_str" "$week_str" "$model_str" "$cost_str" "$burn_str" "$ctx_str"; do
  [[ -n "$seg" ]] && out="${out}${out:+ | }${seg}"
done
printf '%s\n' "$out"
