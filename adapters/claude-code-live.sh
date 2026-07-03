#!/bin/bash
# Adapter: claude-code-live —— 无 stdin 的 Claude Code 实时采集
#   供外部消费者(VS Code 扩展 / tmux / menubar)定时轮询。适用场景:VS Code 扩展面板等
#   SDK 会话不会触发 statusLine,拿不到官方 stdin,由本 adapter 自行重建一份"尽力而为"
#   的 statusline 输入 JSON,再复用现成的 claude-code + ccusage 两个 adapter。
#
#   数据来源:
#     会话定位  ~/.claude/projects/<项目>/<会话id>.jsonl 中 mtime 最新者
#               (只认两层结构,避开 subagents/workflows 等嵌套 jsonl)
#     账号额度  终端会话每次刷新写入的 /tmp/ai-statusline-input.json 缓存;
#               超龄(默认 900s)或窗口 resets_at 已过期则丢弃该窗口,
#               由 claude-code adapter 自然降级为时间估算(mode = "time")
#     模型名    缓存与当前会话一致时用缓存 display_name,否则取 transcript 末尾
#               assistant 消息的 model id 经 aisl_pretty_model_id 美化
#     用量      合成 {session_id, transcript_path, model} 喂给 ccusage adapter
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

# --- 1) 定位最新会话 transcript ---
# 不能用 xargs|ls -t:文件数超一批时 xargs 分块执行,ls 只保证块内有序,
# head -1 可能取到旧会话;改为 stat 输出 mtime 做全局排序
transcript=$(find "$PROJ_DIR" -mindepth 2 -maxdepth 2 -name '*.jsonl' -type f -print0 2>/dev/null \
  | xargs -0 stat -f '%m %N' 2>/dev/null | sort -rn | head -1 | sed 's/^[0-9]\{1,\} //')
sid=""
[[ -n "$transcript" ]] && sid=$(basename "$transcript" .jsonl)

# --- 2) 账号级额度缓存(新鲜且窗口未过期才用) ---
cache_json=""
rate_limits="null"
cache_age=""
# /tmp 下的固定路径可被本机其他用户抢注,只信任属主为自己的缓存文件
if [[ -f "$CACHE" && "$(stat -f %u "$CACHE" 2>/dev/null)" == "$(id -u)" ]]; then
  mtime=$(stat -f %m "$CACHE" 2>/dev/null || echo 0)
  if (( now - mtime <= MAX_AGE )); then
    cache_age=$(( now - mtime ))
    cache_json=$(cat "$CACHE" 2>/dev/null)
    rate_limits=$(printf '%s' "$cache_json" | jq --argjson now "$now" '
      .rate_limits // null
      | if . == null then null
        else
          ( if ((.five_hour.resets_at // .five_hour_window.resets_at // 0) < $now)
              then del(.five_hour, .five_hour_window) else . end )
        | ( if ((.seven_day.resets_at // .weekly.resets_at // .week.resets_at // 0) < $now)
              then del(.seven_day, .weekly, .week) else . end )
        end' 2>/dev/null)
    [[ -z "$rate_limits" ]] && rate_limits="null"
  fi
fi

# --- 3) 模型展示名 + 会话级字段透传 ---
# 缓存与当前会话为同一会话时,官方 cost/context_window 原样透传给 ccusage,
# 使输出与真实终端状态栏一致(否则 ccusage 对新模型可能按默认 200k 窗口估算上下文%)
model_display=""
cost_json="null"
cw_json="null"
if [[ -n "$cache_json" && -n "$sid" ]]; then
  cache_sid=$(printf '%s' "$cache_json" | jq -r '.session_id // empty' 2>/dev/null)
  if [[ "$cache_sid" == "$sid" ]]; then
    model_display=$(printf '%s' "$cache_json" | jq -r '.model.display_name // empty' 2>/dev/null)
    cost_json=$(printf '%s' "$cache_json" | jq -c '.cost // null' 2>/dev/null)
    cw_json=$(printf '%s' "$cache_json" | jq -c '.context_window // null' 2>/dev/null)
    [[ -z "$cost_json" ]] && cost_json="null"
    [[ -z "$cw_json" ]] && cw_json="null"
  fi
fi
if [[ -z "$model_display" && -n "$transcript" ]]; then
  model_raw=$(tail -n 80 "$transcript" 2>/dev/null \
    | jq -r '.message.model // empty' 2>/dev/null \
    | grep -v '<synthetic>' | grep -v '^$' | tail -1)
  model_display=$(aisl_pretty_model_id "${model_raw:-}")
fi

# --- 4) 重建 statusline 输入,复用 claude-code + ccusage 两个 adapter ---
synth=$(jq -n \
  --arg sid "$sid" --arg tp "${transcript:-}" --arg md "$model_display" \
  --argjson rl "$rate_limits" --argjson cost "$cost_json" --argjson cw "$cw_json" \
  '{
    session_id:      (if $sid == "" then null else $sid end),
    transcript_path: (if $tp  == "" then null else $tp  end),
    model:           (if $md  == "" then null else {display_name: $md} end),
    rate_limits:     $rl,
    cost:            $cost,
    context_window:  $cw
  }')

quota_json=$(printf '%s' "$synth" | bash "$AISL_ROOT/adapters/claude-code.sh")
usage_json=$(printf '%s' "$synth" | bash "$AISL_ROOT/adapters/ccusage.sh" "$@")
[[ -z "$quota_json" ]] && quota_json='{}'
[[ -z "$usage_json" ]] && usage_json='{"usage":{}}'

# 缓存额度在轮询期间是冻结值:超过 FRESH_AGE 秒即附 quota.stale_seconds,
# 渲染端据此加 ≈ 前缀/年龄标注,避免把旧值当成实时精确额度。
# 窗口全被过期过滤时 rate_limits 是 {} 而非 null,此时额度走时间估算,不该标 stale
rl_windows=$(printf '%s' "$rate_limits" | jq -r 'if type=="object" then length else 0 end' 2>/dev/null)
if [[ -n "$cache_age" ]] && (( ${rl_windows:-0} > 0 && cache_age > FRESH_AGE )); then
  annotated=$(printf '%s' "$quota_json" \
    | jq -c --argjson a "$cache_age" '.quota.stale_seconds = $a' 2>/dev/null)
  [[ -n "$annotated" ]] && quota_json="$annotated"
fi

printf '%s\n%s' "$quota_json" "$usage_json" | jq -s -c '.[0] * .[1] | .source = "claude-code-live"'
