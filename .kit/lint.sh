#!/bin/sh
# Swift 检查,只查不改。
#   lint.sh staged <仓库根>   查暂存区里的内容(部分暂存时与工作区不同)
#   lint.sh all <仓库根>      查全仓
# 仓库里没有某个工具的配置就跳过那个工具;有配置却没装工具算不通过,免得假通过。
set -u
PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"  # 图形 git 客户端的 PATH 里常没有它们
mode=$1 root=$(cd "$2" && pwd -P)
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d) || exit 1
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
trap 'exit 130' INT TERM HUP
if [ "$mode" = staged ]; then
  git -C "$root" diff --cached --name-only -z --diff-filter=ACMR -- '*.swift' >"$tmp/list"
  [ -s "$tmp/list" ] || exit 0
  tree="$tmp/tree"; mkdir "$tree"
  { git -C "$root" ls-files -z -- ':(glob)**/.swiftlint.yml' .swiftformat; cat "$tmp/list"; } |
    git -C "$root" checkout-index --prefix="$tree/" -z --stdin || exit 1
else
  git -C "$root" ls-files -z -- '*.swift' >"$tmp/list"
  [ -s "$tmp/list" ] || exit 0
  tree=$root
fi
bad=0
[ -f "$root/kit.conf" ] && . "$root/kit.conf"
strict=--strict; [ "${KIT_LINT_STRICT:-1}" = 1 ] || strict=""
run() { # <工具> <配置> <参数…>
  tool=$1 conf=$2; shift 2
  if [ ! -f "$tree/$conf" ]; then
    [ ! -f "$root/$conf" ] || echo "⚠️  $conf 还没 git add,这次没查 $tool" >&2
    return 0
  fi
  command -v "$tool" >/dev/null || { echo "✋ 没装 $tool:brew install $tool" >&2; bad=1; return; }
  (cd "$tree" && sh "$here/limit.sh" 120 "$tool" sh -c 'l=$1; shift; xargs -0 "$@" <"$l"' sh "$tmp/list" "$tool" "$@") >"$tmp/out" 2>&1
  rc=$?
  [ $rc = 0 ] && return
  # 名单里全是配置排除掉的文件时 swiftlint 也报错退出,那不是违规。
  [ "$tool" = swiftlint ] && [ -s "$tmp/out" ] && ! grep -qv 'No lintable files found' "$tmp/out" && return
  sed "s|$tree/||g; s|${tree#/private}/||g" "$tmp/out" >&2
  bad=1
}
run swiftlint .swiftlint.yml lint $strict --quiet --force-exclude
run swiftformat .swiftformat --lint
[ $bad = 0 ] || { echo "✋ Swift 检查没过。排版问题用 swiftformat <文件> 修,再 git add" >&2; exit 1; }
