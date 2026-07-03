#!/bin/bash
# 安装 VS Code 扩展渲染端:打包 integrations/vscode 为 .vsix 并安装。
# 优先 vsce + code CLI;两者缺一则回退为直接复制到 ~/.vscode/extensions。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXT_DIR="$ROOT/integrations/vscode"
cd "$EXT_DIR"

# vsce 要求包内有 LICENSE,从仓库根同步一份
[[ -f LICENSE ]] || cp "$ROOT/LICENSE" LICENSE 2>/dev/null || true

# 定位"真正的" VS Code CLI:PATH 上的 code 可能被 Trae/Cursor 等分身占用,
# 只有解析路径落在 Visual Studio Code.app 里的才可信,否则从常见安装位置兜底
find_code_cli() {
  local c
  if command -v code >/dev/null 2>&1; then
    c=$(command -v code)
    [[ "$(readlink "$c" 2>/dev/null || echo "$c")" == *"Visual Studio Code.app"* ]] && { echo "$c"; return; }
  fi
  for c in \
    "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" \
    "$HOME/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" \
    /Applications/*/"Visual Studio Code.app/Contents/Resources/app/bin/code"; do
    [[ -x "$c" ]] && { echo "$c"; return; }
  done
  return 0   # 找不到也正常返回:set -e 下非零会杀死脚本,导致目录回退分支不可达
}
CODE_CLI=$(find_code_cli) || true

VSIX=""
if command -v npx >/dev/null 2>&1; then
  echo "▸ 使用 @vscode/vsce 打包 …"
  if npx -y @vscode/vsce package --allow-missing-repository -o ai-statusline.vsix; then
    VSIX="$EXT_DIR/ai-statusline.vsix"
  fi
fi

if [[ -n "$VSIX" && -n "$CODE_CLI" ]]; then
  "$CODE_CLI" --install-extension "$VSIX" --force
  echo "✅ 已通过 code CLI 安装($CODE_CLI)。重载 VS Code 窗口后生效(⌘⇧P → Reload Window)"
else
  ver=$(jq -r .version package.json)
  dest="$HOME/.vscode/extensions/qicui.ai-statusline-$ver"
  echo "▸ vsce 或 code CLI 不可用,回退为目录安装: $dest"
  rm -rf "$dest"
  mkdir -p "$dest"
  cp -R "$EXT_DIR"/. "$dest"/
  rm -f "$dest/ai-statusline.vsix"
  echo "✅ 已复制安装。重启 VS Code 后生效"
  echo "⚠ 注意:目录安装在新版 VS Code 中可能不被加载;若重启后无状态栏,请装好 Node(npx)后重跑本脚本走 vsix 安装"
fi
