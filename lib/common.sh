# shellcheck shell=bash
# ai-statusline 公共库：被 adapters / renderers 通过 `source` 引入。
# 只放纯函数，不产生任何 stdout 输出。

# --- ccusage 运行器：优先 bunx，没装 bun 时回退 npx，都没有则返回 127 ---
aisl_ccusage() {
  if command -v bunx >/dev/null 2>&1; then
    bunx ccusage "$@"
  elif command -v npx >/dev/null 2>&1; then
    npx -y ccusage "$@"
  else
    return 127
  fi
}

# --- 去掉模型名里的 "(1M context)" 等噪声后缀，并 trim 两端空格 ---
aisl_strip_model() {
  printf '%s' "$1" | sed -E 's/ *\(1M context\)//g; s/^[[:space:]]+//; s/[[:space:]]+$//'
}

# --- epoch -> "M/D HH:MM"（BSD date；Linux 需改 GNU 风格）---
aisl_fmt_reset() {
  local epoch="$1"
  [[ -z "$epoch" || "$epoch" == "null" ]] && return
  date -j -r "$epoch" "+%-m/%-d %H:%M" 2>/dev/null
}

# --- epoch -> "HH:MM"（5h 窗口重置一定在当天/次日凌晨，只显示时:分）---
aisl_fmt_reset_short() {
  local epoch="$1"
  [[ -z "$epoch" || "$epoch" == "null" ]] && return
  date -j -r "$epoch" "+%H:%M" 2>/dev/null
}

# --- 四舍五入为整数 ---
aisl_round_int() { awk -v x="$1" 'BEGIN{printf "%.0f", x}'; }
