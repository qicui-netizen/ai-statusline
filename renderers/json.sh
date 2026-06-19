#!/bin/bash
# Renderer: json —— 直接输出标准化 JSON（紧凑单行），便于其它工具消费
#   (tmux / menu bar / 自定义 prompt 等可读这个结构自行渲染)
set -uo pipefail
jq -c '.' 2>/dev/null || cat
