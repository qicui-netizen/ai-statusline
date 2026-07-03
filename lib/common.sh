# shellcheck shell=bash
# ai-statusline 公共库：被 adapters / renderers 通过 `source` 引入。
# 只放纯函数，不产生任何 stdout 输出。

# --- ccusage 运行器：优先全局二进制(最快)，其次 bunx，再回退 npx，都没有则返回 127 ---
aisl_ccusage() {
  if command -v ccusage >/dev/null 2>&1; then
    command ccusage "$@"
  elif command -v bunx >/dev/null 2>&1; then
    bunx ccusage "$@"
  elif command -v npx >/dev/null 2>&1; then
    npx -y ccusage "$@"
  else
    return 127
  fi
}

# --- `ccusage blocks --active --json` 的 memoize:全量扫描重(实测 >5s CPU),
#     轮询场景不能每次都跑。区块端点(startTime/endTime)在区块滚动前不变,
#     故缓存原始 JSON、由调用方按当前时间重算百分比;空结果也缓存(防止无活动
#     区块时每轮白跑)。区块已结束或缓存超龄(默认 600s)则重新拉取。
#     环境变量: AISL_BLOCKS_CACHE / AISL_BLOCKS_CACHE_TTL ---
aisl_ccusage_blocks_cached() {
  local cache="${AISL_BLOCKS_CACHE:-${TMPDIR:-/tmp}/ai-statusline-blocks-$(id -u).json}"
  local ttl="${AISL_BLOCKS_CACHE_TTL:-600}"
  local now json end_iso end_epoch mtime tmp
  now=$(date +%s)
  if [[ -f "$cache" && "$(stat -f %u "$cache" 2>/dev/null)" == "$(id -u)" ]]; then
    mtime=$(stat -f %m "$cache" 2>/dev/null || echo 0)
    if (( now - mtime <= ttl )); then
      json=$(cat "$cache" 2>/dev/null)
      end_iso=$(printf '%s' "$json" | jq -r '.blocks[0].endTime // empty' 2>/dev/null)
      end_epoch=""
      [[ -n "$end_iso" ]] && end_epoch=$(date -u -j -f "%Y-%m-%dT%H:%M:%S" "${end_iso%.*}" +%s 2>/dev/null)
      # 无区块(负缓存)或区块尚未结束 -> 缓存有效;区块已结束 -> 穿透重取
      if [[ -z "$end_epoch" ]] || (( end_epoch > now )); then
        printf '%s' "$json"
        return 0
      fi
    fi
  fi
  json=$(aisl_ccusage blocks --active --json 2>/dev/null)
  if [[ -n "$json" ]]; then
    tmp=$(mktemp "${cache}.XXXXXX" 2>/dev/null) \
      && printf '%s' "$json" > "$tmp" 2>/dev/null \
      && mv -f "$tmp" "$cache" 2>/dev/null
    printf '%s' "$json"
  fi
  return 0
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

# --- 模型 id -> 展示名: claude-fable-5 -> "Fable 5"; claude-opus-4-8 -> "Opus 4.8";
#     claude-haiku-4-5-20251001 -> "Haiku 4.5"（去 claude 前缀与 8 位日期后缀，数字段用 . 连接）---
aisl_pretty_model_id() {
  [[ -z "${1:-}" ]] && return
  printf '%s' "$1" | awk -F- '{
    start = 1; if ($1 == "claude") start = 2
    end = NF; if ($NF ~ /^[0-9]{8}$/) end = NF - 1
    name = ""; ver = ""
    for (i = start; i <= end; i++) {
      if ($i ~ /^[0-9]+$/) ver = (ver == "" ? $i : ver "." $i)
      else { w = toupper(substr($i,1,1)) substr($i,2); name = (name == "" ? w : name " " w) }
    }
    out = name
    if (ver != "") out = (out == "" ? ver : out " " ver)
    printf "%s", out
  }'
}
