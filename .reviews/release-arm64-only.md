---

# Code Review — feature/release-arm64-only

Reviewer: 独立评审会话(zcode subagent,未参与本分支开发)
Date: 2027-01-01
Reviewed-Head: 48e2c77
Verdict: APPROVED
Scope:  2 files changed, 5 insertions(+), 3 deletions(-)

```
.github/workflows/release.yml
AGENTS.md
```

## Findings

- 无 P1 / P2。
- P3(仓库级,不阻塞本分支):`sh scripts/lint.sh` 全仓模式 exit 1——~27 条预存 SwiftLint warning + SwiftFormat 全仓格式漂移(如 NemoNotchTests/ModelContextWindowTests.swift:83、NemoNotch/Notch/CompletionFlashView.swift:20 等),全部在本分支未触及的文件里(diff 含 0 个 `.swift`,机械可证非分支引入)。修法:另开任务跑 `sh scripts/lint.sh --fix` 清基线,否则每次评审的全仓 lint 都是红的,真失败会被噪音淹没。
- 范围判断说明(非 finding):`build.sh` 的 `--x86` 本机选项保留(build.sh:10-25),用户拍板与分支范围均框定在 CI 发版(release workflow),本机构建选项不在范围内,保留正确。

## 审查清单(评审者逐项过,不适用项标 N/A)

- [x] **判别剃刀**:N/A——无新增/改动测试;CI workflow 无本地测试目标,唯一第 4 级验证是打 tag 后 Actions 实跑(下一版 tag 时自证)。
- [x] **证据纪律**:本分支可本地验证的部分已亲跑并引退出码——`sh scripts/doc-audit.sh` exit 0、`sh scripts/check-arch.sh` exit 0、`sh scripts/lint.sh` exit 1(预存漂移,见 Findings)、YAML 语法 `ruby -ryaml` exit 0(actionlint 本机未装,`command -v` 失败)。无 Swift 改动(diff 0 个 `.swift`),按指引未跑 affected-tests.sh;无新守卫/新测试,mutate.sh 不适用。
- [N/A] **Swift 6 并发**:无 Swift 改动。
- [x] **最小改动**:2 文件 5+/3-,每行可追溯到拍板。保留单元素 `matrix: [arm64]` 而非删掉整个 strategy 块是最小改法——build/DMG/upload 三处 `${{ matrix.arch }}` 引用不动,未来恢复 leg 只改一行;v0.7.0 双 leg 追加 release notes 的历史教训注释保留(对未来重加 leg 仍有参考价值)。
- [x] **错误路径**:响亮失败保持——`release-notes` 仍 `needs: build`(release.yml:90),build leg 失败则 release notes 不生成、CI 红而非静默出半截 release;单 leg 下 `fail-fast: false` 无意义但无害。
- [x] **坑总目录对照**:AGENTS.md Release 行与 workflow 同提交更新(提交信息明说了这一点);「事实变了,代码与手册同一提交改」的精神已满足(doc-audit 无 release 架构成对断言,散文口径靠本分支自查)。
- [x] **教训候选**:有,见下。
- [x] **文档同步**:AGENTS.md:31 Release 行改为「Actions 只出 arm64 DMG…不编译 x86——2027-01-01 用户拍板,v0.10.0 是最后一版带 x86_64 DMG 的」,与 workflow 实际行为一致;README.md / README_CN.md / docs/ 中英文 grep(x86|双架构|dual-arch|both legs|two DMG)零残留;`AGENTS.md:27` 的「arm64 默认 / --x86」是 build.sh 本机选项描述,正确保留。
- [x] **工作流机制清场**:本分支触及 CI,旧口径全仓 grep 已做——「双架构」在 AGENTS.md 仅剩 Release 行新表述;英文 `dual-arch`/`x86` 在 README/docs/.github 零残留(release.yml:23-24 的 "x86_64 leg" 是新注释在陈述拍板事实,非旧口径)。

## 评审方法提示(给评审会话)

在 worktree 里:`git diff 899dc2cebd20c33fbbbb0e597f9522462dea245d...HEAD` 看全量改动;重要文件直接读上下文,
别只看 diff 片段。发现问题先列 Findings(标 CHANGES_NEEDED),修完复审再改
APPROVED。APPROVED 意味着:"我愿意为这个合并背书"——不是"看起来没毛病"。

## 教训候选

- `scripts/lint.sh` 全仓模式在 develop 基线上非绿(预存 SwiftFormat 漂移 + ~27 条 SwiftLint warning):判据是「不带 `--staged` 跑门禁的分支(纯 CI/文档改动)永远拿到 exit 1」,预存失败会训练评审忽略 lint 红灯。建议记入 guardrail-backlog:要么定期跑 `--fix` 清基线,要么让 lint.sh 在纯非 Swift 分支上短路(与 `--staged` 无 Swift 文件时 exit 0 同款语义)。

---

**背书理由**:改动是把发版矩阵 `[arm64, x86_64]` 收成 `[arm64]` 加两行拍板注释,workflow 内三处 `${{ matrix.arch }}` 参数化引用天然兼容单 leg,`release-notes` 的 `needs: build` 依赖语义不变;AGENTS.md 手册行同提交同步且 grep 证明中英文旧口径零残留;doc-audit、check-arch、YAML 语法验证均绿。唯一的 lint exit 1 已机械证明与本分支无关。bug 专项镜头 N/A(非修 bug 分支;旧口径清场即第③条,已做)。
