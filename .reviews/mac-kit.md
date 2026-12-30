# Code Review — feature/mac-kit

Reviewer: 独立评审子代理(Claude,未参与本分支开发;与前两轮同一评审员)
Date: 2026-12-29
Reviewed-Head: b6dd953
Verdict: APPROVED
Scope: 增量复审 c14b1b2..HEAD:2 files changed, 6 insertions(+), 4 deletions(-)(全分支:18 files changed, 574 insertions(+), 136 deletions(-))

```
.kit/MANIFEST
.kit/ai/guard.sh
```

## Findings

### 历次结论
- **首轮 @ 33434f4:CHANGES_NEEDED。** 1 条 P2:护栏漏拦带 `rtk`、`env -u`、`timeout` 前缀的命令。5 条 P3:AGENTS.md 三处旧口径、首次换证书的重试提示走不通、防休眠开着时可能装不上。
- **第二轮 @ c14b1b2:APPROVED。** 首轮的 P2 与 P3 均已处理。新提 3 条 P3,都在 `.kit/ai/guard.sh`:转义反引号误拦、提交说明正文误拦、`rtk` 带选项时漏拦。
- **本轮 @ b6dd953:APPROVED。** 第二轮的 3 条 P3 全部修好,没有新问题。

### 第二轮 P3 核对(均为实测,梯级 4)
- **[已修好] .kit/ai/guard.sh:29 — 转义反引号误拦。** ``git commit -m "docs: 说明 \`sudo ls\` 不许用"`` 和含 `\$(sudo ls)` 的 PR 正文现在放行;没转义的反引号和 `"$(sudo ls)"` 仍然 deny。
- **[已修好] .kit/ai/guard.sh:17-18 — 提交说明正文误拦。** `sh x.sh && git commit -F - <<'EOF'` 的正文不再当命令;`sh <<EOF`、`cd x && bash -s <<EOF`、`cat <<EOF | sh` 里的 `sudo` 仍然 deny。
- **[已修好] .kit/ai/guard.sh:92 — `rtk` 带选项漏拦。** `rtk -u git push --force`、`rtk --ultra-compact git push -f`、`rtk -v proxy git push -f` 全部 deny。

### 本轮新增
无。

### 核对通过
- 首轮 P2 的 4 种写法重跑,仍全部 deny。
- `sh scripts/doc-audit.sh`、`sh scripts/check-arch.sh`、`sh scripts/plan-audit.sh` 退出码均为 0;`build.sh` 语法检查通过。
- `sh scripts/lint.sh` 退出码 1,与前两轮相同,是存量的 SwiftFormat 不一致。全分支对 `*.swift`、`.swiftformat`、`.swiftlint.yml` 的 diff 为空,不是本分支引入。
- playbook 的 `kit/test.sh` 130 条全过,退出码 0。
- `.kit/` 与 playbook 提交 `18d1ab3` 的 `payload/` 一致,MANIFEST 校验一致。

### 证据完备度
三轮都没有跑 build.sh,也没有在真实的 NemoNotch 上装机。统一证书的签名和换装只在临时目录里用假 app 验证过。系统授权能否跨重装保留没有实测,要等首次装机后确认。

### 教训候选
- .kit/ai/guard.sh — 护栏每改一次,漏拦和误拦两个方向都要补用例。本分支三轮里,修漏拦带来过误拦。
- .kit/ai/guard.sh:92 — 剥命令前缀(`rtk`、`env`、`timeout`)时,前缀自己的选项也要剥;用例要包含本机实际在用的包装命令。
- .kit/install-app.sh — 判断 app 是否在运行不能只看程序路径,同一个程序可能带 `--mcp` 长期驻留(remotesync 实例,已修)。

## 审查清单(评审者逐项过,不适用项标 N/A)

- [x] **判别剃刀**:本仓没有新增测试;kit 新增的 5 条用例断言具体的 allow/deny 结果,两个方向都有。
- [x] **证据纪律**:提交信息没有验证声明;上面的结论由评审亲跑。
- [x] **Swift 6 并发**:N/A,无 Swift 改动。
- [x] **最小改动**:只改了护栏的三处判断和对应的 MANIFEST。
- [x] **错误路径**:护栏脚本出错时仍以退出码 2 拦下,没有改成放行。
- [x] **坑总目录对照**:本轮没有触及 AGENTS.md 已登记的坑;签名与 TCC、防休眠退出在前两轮已对照。
- [x] **教训候选**:有,见上。
- [x] **文档同步**:本轮不涉及行为说明的变化,AGENTS.md 无需再改。
- [x] **工作流机制清场**:N/A,本轮没有触及 hooks/scripts/CI;前两轮已清。
