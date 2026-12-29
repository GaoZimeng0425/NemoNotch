#!/bin/sh
# 统一签名。一次性命令,跑完即止,没有等待。
#   sign.sh check [App 名]              证书在不在、还剩几天;给了 App 名,再看装着的那份会不会换签名身份
#   sign.sh identity                    只输出证书指纹,给要自己调 codesign 的脚本用
#   sign.sh sign <X.app> [--entitlements <包内相对路径>=<文件>]...   主程序的相对路径写 .
#   sign.sh verify <X.app>              签名完整,且出自统一的团队
#   sign.sh kind <X.app>                只输出一个词:unified adhoc other none
# 按证书编号找出当前有效的那张,再用指纹签:续签后会留下同名的过期旧证书,按名字签有歧义。
# 找不到就停,不悄悄换成临时签名:身份一变,系统授权(辅助功能、录屏等)全部作废。
# 只有显式设 KIT_SIGN_IDENTITY=- 才用临时签名。
set -u
CERT_ID="${KIT_CERT_ID:-4PL2C7UG9F}"
TEAM_ID="${KIT_TEAM_ID:-YHT8FN67G3}"
die() { echo "✋ $*" >&2; exit 1; }

resolve() {
  if [ -n "${KIT_SIGN_IDENTITY:-}" ]; then echo "$KIT_SIGN_IDENTITY"; return; fi
  security find-identity -v -p codesigning | awk -v id="($CERT_ID)" 'index($0, id) { print $2; exit }'
}

need_identity() {
  IDENTITY=$(resolve)
  [ -n "$IDENTITY" ] || die "钥匙串里没有编号 $CERT_ID 的有效证书(没建过或已过期)。
   Xcode → Settings → Accounts → Manage Certificates 新建一张 Apple Development 证书后重跑。"
}

check() {
  need_identity
  [ -z "${KIT_SIGN_IDENTITY:-}" ] || { echo "⚠️  显式指定了签名身份:$KIT_SIGN_IDENTITY"; return; }
  pem=$(security find-certificate -a -Z -p | awk -v h="$IDENTITY" '
    /^SHA-1 hash:/ { on = ($3 == h) } on && /BEGIN CERT/ { p = 1 } on && p { print } /END CERT/ { if (on && p) exit; p = 0 }')
  [ -n "$pem" ] || die "读不到证书内容,有效期没查成"
  if printf '%s\n' "$pem" | openssl x509 -noout -checkend 2592000 >/dev/null; then
    echo "✅ 证书 $CERT_ID 有效,30 天内不会过期"
  else
    echo "⚠️  证书 $CERT_ID 30 天内过期,去 Xcode 续一张" >&2
  fi
  # 编译前就说,别编译完才在装机那步停下。
  dest="${KIT_INSTALL_DIR:-/Applications}/${1:-}.app"
  [ -n "${1:-}" ] && [ -d "$dest" ] && [ "${KIT_ACCEPT_NEW_IDENTITY:-0}" != 1 ] || return 0
  old=$(kind "$dest")
  [ "$old" = unified ] || die "装着的 $1 签名身份不同($old → unified),换过去后系统授权要重新允许一遍。
   确认要换:KIT_ACCEPT_NEW_IDENTITY=1 重跑一次,以后不用再加"
}

kind() {
  info=$(codesign -dvv "$1" 2>&1) || { echo none; return; }
  case "$info" in
    *"TeamIdentifier=$TEAM_ID"*) echo unified ;;
    *Signature=adhoc*) echo adhoc ;;
    *) echo other ;;
  esac
}

# 包里所有程序文件(按文件头认,不看后缀和执行权限)。
machos() {
  find "$1/Contents" -type f -print0 | perl -0ne '
    chomp; open(my $f, "<", $_) or die "读不了 $_\n"; read($f, my $b, 8) == 8 or next;
    my ($m, $n) = unpack("NN", $b);
    print "$_\n" if $m == 0xfeedface || $m == 0xfeedfacf || $m == 0xcefaedfe || $m == 0xcffaedfe
      || ($m == 0xcafebabe || $m == 0xcafebabf) && $n < 32;  # 后者与 Java class 同头,靠架构数区分'
}

# 要单独签的东西:某个包的主程序换成那个包(签它等于签整个包),其余就是文件本身。
unit_of() {
  case "$1" in
    */Contents/MacOS/*)
      b="${1%/Contents/MacOS/*}"
      [ "$(plutil -extract CFBundleExecutable raw "$b/Contents/Info.plist" 2>/dev/null)" = "${1##*/}" ] && { echo "$b"; return; } ;;
    *.framework/*)
      fw="${1%.framework/*}"
      case "${1#"$fw".framework/}" in "${fw##*/}"|Versions/*/"${fw##*/}") echo "$fw.framework"; return ;; esac ;;
  esac
  echo "$1"
}

sign_one() { # <路径> <相对路径>
  ent=""
  while IFS= read -r pair; do
    [ "${pair%%=*}" = "$2" ] && ent="${pair#*=}"
  done <<EOF
$ENTITLEMENTS
EOF
  # 保留 hardened runtime 标记;独立程序再保留标识,有的靠它互相校验。
  # 包不保留标识:编译器会先按文件名起一个,留下它就不是 bundle id 了,系统授权会丢。
  keep=flags; [ -d "$1" ] || keep=flags,identifier
  if [ -n "$ent" ]; then
    codesign --force --timestamp=none --sign "$IDENTITY" --preserve-metadata=$keep --entitlements "$ent" "$1"
  else
    codesign --force --timestamp=none --sign "$IDENTITY" --preserve-metadata=$keep,entitlements "$1"
  fi || die "签名失败:$2"
}

sign() {
  app="${1%/}"; shift
  [ -d "$app/Contents" ] || die "不是 app 包:$app"
  list=$(mktemp) || exit 1
  trap 'rm -f "$list" "$list.raw"' EXIT
  machos "$app" >"$list.raw" || die "没列全包里的程序"
  # 由里到外签。不用 --deep:它不保证签到 LaunchDaemons 里的独立程序,系统会拒绝启动。
  while IFS= read -r f; do unit_of "$f"; done <"$list.raw" |
    grep -vxF "$app" | awk -F/ '{ print NF "\t" $0 }' | sort -rn | uniq | cut -f2- >"$list"
  ENTITLEMENTS=""
  while [ $# -gt 0 ]; do
    [ "$1" = "--entitlements" ] && [ $# -ge 2 ] || die "用法见文件头"
    rel="${2%%=*}"; rel="${rel%/}"; ent="${2#*=}"
    [ "$rel" = . ] || grep -qxF "$app/$rel" "$list" || die "$rel 不是能单独签的东西(包写到包目录,主程序写 .)"
    [ -f "$ent" ] || die "找不到权限文件 $ent"
    ENTITLEMENTS="$ENTITLEMENTS
$rel=$ent"; shift 2
  done
  need_identity
  while IFS= read -r item; do sign_one "$item" "${item#"$app"/}"; done <"$list"
  sign_one "$app" .
  if [ -n "${KIT_SIGN_IDENTITY:-}" ]; then
    codesign --verify --deep --strict "$app" || die "签名校验失败:$app"
    echo "⚠️  按 KIT_SIGN_IDENTITY 签的,不是统一签名:$app"
  else verify "$app"; fi
}

verify() {
  codesign --verify --deep --strict "$1" || die "签名校验失败:$1"
  inner=$(machos "$1") || die "没列全包里的程序"
  while IFS= read -r f; do
    [ "$(kind "$f")" = unified ] || die "不是统一签名:$f"
  done <<EOF
$inner
EOF
  [ "$(kind "$1")" = unified ] || die "不是统一签名:$1"
  echo "✅ 统一签名:$1"
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  check) check "$@" ;;
  identity) need_identity; echo "$IDENTITY" ;;
  sign|verify|kind) [ $# -ge 1 ] || die "缺 app 路径"; "$cmd" "$@" ;;
  *) sed -n '2,7p' "$0" >&2; exit 2 ;;
esac
