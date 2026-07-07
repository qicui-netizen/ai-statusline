#!/bin/bash
# Adapter: claude-code-live —— 无 stdin 的 Claude Code 实时采集
#   供外部消费者(VS Code 扩展 / tmux / menubar)定时轮询。VS Code 扩展面板等 SDK 会话
#   不会触发 statusLine,拿不到官方 stdin。本 adapter 按下述优先级取数:
#
#     ① 新鲜缓存(≤ MAX_AGE):终端会话每次刷新把官方 statusLine payload 原子写入
#        /tmp/ai-statusline-input.json。缓存新鲜时,直接把该 payload(剔除已过期额度窗口后)
#        重新喂给 claude-code + ccusage —— 与终端底部状态栏用的是同一份输入,做到逐字一致。
#        ccusage 按 payload 里的 transcript_path 实时重算 cost/context,故用量始终最新;
#        仅 rate_limits 冻结在缓存时刻,超过 FRESH_AGE 秒即附 quota.stale_seconds 供渲染端标 ≈。
#
#     ② 无新鲜缓存:退回"尽力而为"重建 —— 全局 mtime 最新的会话 transcript 定位当前会话,
#        额度无来源转为时间估算(mode = "time")。纯 VS Code(无终端会话)场景走此路。
#
#   为何以缓存会话为准:曾经即便缓存新鲜也一律用"全局最新 transcript"定位会话,常与缓存
#   所属的前台终端会话不是同一个(后台 workflow / 别的项目 transcript 更新更晚),导致
#   cost/context/model 张冠李戴(如上下文显示 111%)。缓存的 session_id 才是最近真正渲染过
#   statusLine 的前台会话,新鲜时应以它为准,VS Code 才能与终端状态栏一致。
#
#   输出(stdout): 标准化 JSON —— source / model / quota / usage
#     (缓存额度超过 AISL_LIVE_FRESH_AGE 秒时附 quota.stale_seconds,供渲染端加 ≈ 标记)
#   环境变量: AISL_LIVE_CACHE / AISL_LIVE_CACHE_MAX_AGE / AISL_LIVE_FRESH_AGE / AISL_LIVE_PROJECTS_DIR
set -uo pipefail
: "${AISL_ROOT:?AISL_ROOT 未设置}"
# shellcheck source=../lib/common.sh
source "$AISL_ROOT/lib/common.sh"

CACHE="${AISL_LIVE_CACHE:-/tmp/ai-statusline-input.json}"
MAX_AGE="${AISL_LIVE_CACHE_MAX_AGE:-900}"
FRESH_AGE="${AISL_LIVE_FRESH_AGE:-120}"
PROJ_DIR="${AISL_LIVE_PROJECTS_DIR:-$HOME/.claude/projects}"

command -v jq >/dev/null 2>&1 || { printf '{"source":"claude-code-live"}\n'; exit 0; }

now=$(date +%s)

# 合并 quota + usage 两段、统一 source,输出标准化 JSON
emit() {  # $1=quota_json  $2=usage_json
  local quota="${1:-}" usage="${2:-}"
  [[ -z "$quota" ]] && quota='{}'
  [[ -z "$usage" ]] && usage='{"usage":{}}'
  printf '%s\n%s' "$quota" "$usage" | jq -s -c '.[0] * .[1] | .source = "claude-code-live"'
}

# --- 1) 新鲜缓存优先:以缓存所属会话为准,重放官方 payload ---
# /tmp 下的固定路径可被本机其他用户抢注,只信任属主为自己的缓存文件
cache_json=""
if [[ -f "$CACHE" && "$(stat -f %u "$CACHE" 2>/dev/null)" == "$(id -u)" ]]; then
  mtime=$(stat -f %m "$CACHE" 2>/dev/null || echo 0)
  if (( now - mtime <= MAX_AGE )); then
    cache_json=$(cat "$CACHE" 2>/dev/null)
    # 必须含会话定位字段才可信,否则视为不可用、走重建兜底
    printf '%s' "$cache_json" | jq -e '.session_id and .transcript_path' >/dev/null 2>&1 || cache_json=""
    cache_age=$(( now - mtime ))
  fi
fi

if [[ -n "$cache_json" ]]; then
  # 剔除已过期额度窗口:重置时间已过 → 该窗口配额已归零,缓存里的旧 used_percentage 失真,
  # 删掉后交给 claude-code adapter 对该窗口自然降级为时间估算
  payload=$(printf '%s' "$cache_json" | jq -c --argjson now "$now" '
    if .rate_limits then
      .rate_limits |= (
        ( if ((.five_hour.resets_at // .five_hour_window.resets_at // 0) < $now)
            then del(.five_hour, .five_hour_window) else . end )
        | ( if ((.seven_day.resets_at // .weekly.resets_at // .week.resets_at // 0) < $now)
              then del(.seven_day, .weekly, .week) else . end )
      )
    else . end' 2>/dev/null)
  [[ -z "$payload" ]] && payload="$cache_json"

  # 与终端状态栏同一条链路:payload → claude-code(额度) + ccusage(用量)
  quota_json=$(printf '%s' "$payload" | bash "$AISL_ROOT/adapters/claude-code.sh")
  usage_json=$(printf '%s' "$payload" | bash "$AISL_ROOT/adapters/ccusage.sh" "$@")

  # 额度是缓存冻结值:仍有窗口且缓存超过 FRESH_AGE → 附 stale_seconds(渲染端加 ≈)。
  # 窗口全被过期过滤时 rate_limits 为 {} 而非有效窗口,此时额度走时间估算,不该标 stale
  rl_windows=$(printf '%s' "$payload" | jq -r '.rate_limits // {} | if type=="object" then length else 0 end' 2>/dev/null)
  if (( ${rl_windows:-0} > 0 )) && (( cache_age > FRESH_AGE )); then
    annotated=$(printf '%s' "${quota_json:-{}}" \
      | jq -c --argjson a "$cache_age" '.quota.stale_seconds = $a' 2>/dev/null)
    [[ -n "$annotated" ]] && quota_json="$annotated"
  fi

  emit "$quota_json" "$usage_json"
  exit 0
fi

# --- 2) 无新鲜缓存:退回"最新 transcript"尽力重建(额度走时间估算) ---
# 不能用 xargs|ls -t:文件数超一批时 xargs 分块执行,ls 只保证块内有序,
# head -1 可能取到旧会话;改为 stat 输出 mtime 做全局排序
transcript=$(find "$PROJ_DIR" -mindepth 2 -maxdepth 2 -name '*.jsonl' -type f -print0 2>/dev/null \
  | xargs -0 stat -f '%m %N' 2>/dev/null | sort -rn | head -1 | sed 's/^[0-9]\{1,\} //')
sid=""
[[ -n "$transcript" ]] && sid=$(basename "$transcript" .jsonl)

# 模型展示名:取 transcript 末尾 assistant 消息的 model id 经 aisl_pretty_model_id 美化
model_display=""
if [[ -n "$transcript" ]]; then
  model_raw=$(tail -n 80 "$transcript" 2>/dev/null \
    | jq -r '.message.model // empty' 2>/dev/null \
    | grep -v '<synthetic>' | grep -v '^$' | tail -1)
  model_display=$(aisl_pretty_model_id "${model_raw:-}")
fi

# 重建一份最小 statusline 输入(无额度来源 → rate_limits=null,quota 走时间估算)
synth=$(jq -n \
  --arg sid "$sid" --arg tp "${transcript:-}" --arg md "$model_display" \
  '{
    session_id:      (if $sid == "" then null else $sid end),
    transcript_path: (if $tp  == "" then null else $tp  end),
    model:           (if $md  == "" then null else {display_name: $md} end),
    rate_limits:     null,
    cost:            null,
    context_window:  null
  }')

quota_json=$(printf '%s' "$synth" | bash "$AISL_ROOT/adapters/claude-code.sh")
usage_json=$(printf '%s' "$synth" | bash "$AISL_ROOT/adapters/ccusage.sh" "$@")

emit "$quota_json" "$usage_json"
