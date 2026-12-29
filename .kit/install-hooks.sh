#!/bin/sh
# 在 .git/hooks 里放转发壳(所有 worktree 共用)。已有别的钩子就停下,不覆盖。可重复跑。
set -eu
root=$(git rev-parse --show-toplevel)
custom=$(git config core.hooksPath || true)
# 设成相对的默认位置等于没设,却会让 worktree 里找不到钩子,去掉。
if [ "$custom" = .git/hooks ]; then git config --unset core.hooksPath; custom=""; fi
[ -z "$custom" ] || { echo "✋ 仓库设了 core.hooksPath=$custom,钩子没装" >&2; exit 1; }
hooks=$(cd "$root" && cd "$(git rev-parse --git-common-dir)" && pwd)/hooks
mkdir -p "$hooks"
for h in pre-commit commit-msg; do
  if [ -e "$hooks/$h" ] && ! grep -q 'mac-kit 转发壳' "$hooks/$h"; then
    echo "✋ 已有自己的 $h 钩子,一个都没装。要换先挪走 $hooks/$h" >&2; exit 1
  fi
done
for h in pre-commit commit-msg; do
  cat >"$hooks/$h.tmp" <<'SHIM'
#!/bin/sh
# mac-kit 转发壳:逻辑都在主检出的 .kit/hooks 里,这里不用改。
h=${0##*/}
primary=$(git worktree list --porcelain | sed -n 's/^worktree //p' | head -n 1)
for kit in "$primary/.kit" "$(git rev-parse --show-toplevel)/.kit"; do
  [ -f "$kit/hooks/$h" ] && exec sh "$kit/hooks/$h" "$kit" "$@"
done
echo "⚠️  找不到 .kit/hooks/$h,这次没检查" >&2
SHIM
  chmod +x "$hooks/$h.tmp"
  mv -f "$hooks/$h.tmp" "$hooks/$h"
done
# 快进合并不触发任何钩子,所以让受保护分支一律产生合并提交;git pull 仍只快进。已有设置不改。
[ -f "$root/kit.conf" ] && . "$root/kit.conf"
for p in ${KIT_PROTECTED-main master}; do
  git config "branch.$p.mergeOptions" >/dev/null || git config "branch.$p.mergeOptions" --no-ff
done
git config pull.ff >/dev/null || git config pull.ff only
echo "✅ 钩子已装:pre-commit、commit-msg"
