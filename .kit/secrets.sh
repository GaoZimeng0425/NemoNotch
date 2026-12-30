#!/bin/sh
# 查暂存区里有没有密钥、证书文件和个人邮箱。有自己钩子的项目,在 pre-commit 里加一行调用它。
# 只看这次新增的行,只报文件名,不把内容打出来。
stop() { echo "✋ $*" >&2; exit 1; }
git -c core.quotePath=false diff --cached --name-only --diff-filter=ACMR | grep -E '(^|/)(\.env(\.[^/]*)?|credentials\.json|[^/]*\.(p12|pem|mobileprovision))$' | grep -vE '\.(example|sample|template)$' >&2 &&
  stop "上面的文件可能含密钥,不提交"
hits=$(git -c core.quotePath=false diff --cached -U0 --no-color --no-ext-diff | perl -ne '
  if (m{^\+\+\+ b/(.*)}) { $f = $1; next }
  next unless /^\+/;
  $why = /-----BEGIN [A-Z ]*PRIVATE KEY-----/ ? "私钥"
    : /\b(?:sk-(?:ant|proj)-[\w-]{20,}|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_\w{30,}|AKIA[0-9A-Z]{16}|xox[baprs]-[\w-]{20,})/ ? "接口密钥"
    : /Apple (?:Development|Distribution): \S+\x40/ ? "证书全名里的邮箱(改用证书编号)" : next;
  print "   $f:$why\n" unless $seen{"$f$why"}++;
')
[ -z "$hits" ] || stop "这次提交里有不该进仓库的内容:
$hits"
exit 0
