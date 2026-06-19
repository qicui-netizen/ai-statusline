#!/bin/bash
# Renderer: compact-en —— 单行英文状态栏
#   形如: ⚡ 5h 98% →14:40 | 📅 wk 98% →6/25 20:00 | 🤖 Opus 4.8 | 💰 $0.40 sess / $8.31 today / $3.07 block | 🔥 $1.69/hr | 🧠 33,345 (3%)
set -uo pipefail

j=$(cat)
get() { printf '%s' "$j" | jq -r "$1 // empty" 2>/dev/null; }
commafmt() { awk -v n="$1" 'function c(x,  s,o){s=sprintf("%d",x);while(length(s)>3){o=","substr(s,length(s)-2)o;s=substr(s,1,length(s)-3)}return s o} BEGIN{printf "%s", c(n)}'; }
money()    { awk -v x="$1" 'BEGIN{printf "%.2f", x}'; }

model=$(get '.model')
sm=$(get '.quota.short_mode');  sr=$(get '.quota.short_remaining_percent');  srt=$(get '.quota.short_reset')
lm=$(get '.quota.long_mode');   lr=$(get '.quota.long_remaining_percent');   lrt=$(get '.quota.long_reset')
session=$(get '.usage.session_cost'); today=$(get '.usage.today_cost'); block=$(get '.usage.block_cost')
burn=$(get '.usage.burn_rate_hour'); ctok=$(get '.usage.context_tokens'); cpct=$(get '.usage.context_percent')

five_str=""
case "$sm" in
  quota) five_str="⚡ 5h ${sr}%"; [[ -n "$srt" ]] && five_str="${five_str} →${srt}" ;;
  time)  if [[ -n "$sr" ]]; then five_str="⏰ blk ${sr}%"; [[ -n "$srt" ]] && five_str="${five_str} (~${srt})"; else five_str="⏰ no block"; fi ;;
  *)     five_str="⏰ no block" ;;
esac

week_str=""
case "$lm" in
  quota) week_str="📅 wk ${lr}%"; [[ -n "$lrt" ]] && week_str="${week_str} →${lrt}" ;;
  time)  [[ -n "$lr" ]] && week_str="📅 wk ${lr}%" ;;
esac

model_str=""; [[ -n "$model" ]] && model_str="🤖 ${model}"

cost_parts=()
[[ -n "$session" ]] && cost_parts+=("\$$(money "$session") sess")
[[ -n "$today"   ]] && cost_parts+=("\$$(money "$today") today")
[[ -n "$block"   ]] && cost_parts+=("\$$(money "$block") block")
cost_str=""
if (( ${#cost_parts[@]} > 0 )); then
  cost_str="💰 ${cost_parts[0]}"
  for ((i=1; i<${#cost_parts[@]}; i++)); do cost_str="${cost_str} / ${cost_parts[$i]}"; done
fi

burn_str=""; [[ -n "$burn" ]] && burn_str="🔥 \$$(money "$burn")/hr"
ctx_str="";  [[ -n "$ctok" ]] && ctx_str="🧠 $(commafmt "$ctok") (${cpct}%)"

out=""
for seg in "$five_str" "$week_str" "$model_str" "$cost_str" "$burn_str" "$ctx_str"; do
  [[ -n "$seg" ]] && out="${out}${out:+ | }${seg}"
done
printf '%s\n' "$out"
