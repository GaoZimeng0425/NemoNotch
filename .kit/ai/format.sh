#!/bin/sh
# AI 改完 Swift 文件后按仓库的 .swiftformat 排版。没配置或没装工具就不动。
f=$(jq -r '.tool_response.filePath // .tool_input.file_path // empty' 2>/dev/null)
case "$f" in *.swift) ;; *) exit 0 ;; esac
[ -f "$f" ] || exit 0
root=$(git -C "$(dirname "$f")" rev-parse --show-toplevel 2>/dev/null) || exit 0
[ -f "$root/.swiftformat" ] && command -v swiftformat >/dev/null || exit 0
cd "$root" && swiftformat --quiet "$f" 2>/dev/null
exit 0
