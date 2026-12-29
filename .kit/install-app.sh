#!/bin/sh
# 签名 → 退出旧的 → 换进 /Applications → 打开。一次性命令;等旧版退出最多 10 秒。
#   install-app.sh <构建出来的 X.app> [--accept-new-identity] [sign.sh 的 --entitlements 参数]
# 签名身份与装着的那份不同会让系统授权全部重来,所以默认停下,要显式加 --accept-new-identity。
# 也可以用环境变量 KIT_ACCEPT_NEW_IDENTITY=1,方便从 build.sh 外面传进来。
# KIT_INSTALL_DIR 可改安装位置;KIT_NO_OPEN=1 装完不打开。
set -u
here=$(cd "$(dirname "$0")" && pwd)
die() { echo "✋ $*" >&2; exit 1; }
[ $# -ge 1 ] && [ -d "$1/Contents" ] || die "用法: install-app.sh <X.app> [--accept-new-identity]"
app=$(cd "$1" && pwd); shift
# 显式指定了签名身份,就是知道身份会变。
[ -n "${KIT_SIGN_IDENTITY:-}" ] && accept=1 || accept="${KIT_ACCEPT_NEW_IDENTITY:-0}"
for a; do
  shift
  if [ "$a" = "--accept-new-identity" ]; then accept=1; else set -- "$@" "$a"; fi
done
name="${app##*/}"
dest="${KIT_INSTALL_DIR:-/Applications}/$name"

sh "$here/sign.sh" sign "$app" "$@" || exit 1
if [ -d "$dest" ] && [ "$accept" = 0 ]; then
  old=$(sh "$here/sign.sh" kind "$dest"); new=$(sh "$here/sign.sh" kind "$app")
  [ "$old" = "$new" ] || die "签名身份会变($old → $new),装上后系统授权要重新允许一遍。
   确认要换,跑一次:sh $here/install-app.sh $app --accept-new-identity(带 --entitlements 的照原样再写一遍)"
fi

# 先拷到旁边再换:拷到一半失败时,原来那份还在。
staged="$dest.new.$$" old_copy="$dest.old.$$"
# 任何一步中断都走这里:原位空了就把旧版放回,放不回就说清楚它在哪。
finish() {
  rm -rf "$staged"
  [ -d "$old_copy" ] || return
  if [ -d "$dest" ]; then rm -rf "$old_copy"
  elif mv "$old_copy" "$dest"; then echo "↩  已放回旧版本" >&2
  else echo "✋ 旧版本没放回去,它在 $old_copy,请手动改名成 $dest" >&2; fi
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
ditto "$app" "$staged" || die "拷贝失败,原来那份没动"

exe="$dest/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist" 2>/dev/null)"
# 带 --mcp 的是给 AI 工具用的后台进程,与主程序同一个文件:不算在跑,也不去结束它。
running() {
  ps -axwwo args= | KIT_EXE="$exe" perl -ne '
    chomp; next unless index($_, $ENV{KIT_EXE}) == 0;
    my $rest = substr($_, length $ENV{KIT_EXE});
    $hit = 1 if $rest =~ /^(?:\s|$)/ && $rest !~ /\s--mcp(?:\s|$)/;
    END { exit($hit ? 0 : 1) }'
}
if running; then
  id=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") || die "读不到 bundle id"
  sh "$here/limit.sh" 10 "请 $name 退出" osascript -e "tell application id \"$id\" to quit" >/dev/null 2>&1
  n=0
  while running && [ $n -lt 20 ]; do sleep 0.5; n=$((n + 1)); done
  running && die "等到上限了(10 秒),停在:$name 还没退出。没有替换。它可能在等你处理弹窗(保存、授权),处理完重跑"
fi
if [ -d "$dest" ]; then mv "$dest" "$old_copy" || die "挪不开旧版本"; fi
mv "$staged" "$dest" || die "新版本换不进去"
echo "✅ 已装到 $dest"
[ "${KIT_NO_OPEN:-0}" = 1 ] || open "$dest"
