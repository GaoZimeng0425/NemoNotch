# Code Review — feature/test-defaults

Reviewer: Claude 独立评审子代理(code-review,未参与本分支开发)
Date: 2027-01-01
Reviewed-Head: 9fbf185
Verdict: APPROVED
Scope:  1 file changed, 8 insertions(+), 2 deletions(-)

```
NemoNotchTests/EdgeBarPlacementTests.swift
```

## Findings

- 无 P1 / P2。
- P3:`NemoNotchTests/EdgeBarPlacementTests.swift:98-103` 的清理依赖 CFPreferences 把绝对路径 suite 落到 `<路径>.plist`,`try?` 会让删除失败静默。本机实测成立,残留最多落在临时目录。修法:不必改。
- P3(既有,不阻塞):`scripts/affected-tests.sh:141` 按文件名映射类名,同文件的第二个套件 `EdgeBarCapsuleMetricsTests`(`EdgeBarPlacementTests.swift:123`)本次没被选中运行。本分支没改它,feat-done 全量会覆盖。修法:另开任务,让选择器枚举改动测试文件里的所有 `@Suite` 类型。
- P3(既有,不阻塞):`sh scripts/lint.sh` exit 1,11 个文件需要格式化,全在 `NemoNotch/` 下,不含本分支改的文件。修法:另开任务清基线。

## 门禁与验证(亲跑)

| 命令 | 结果 |
|---|---|
| `sh scripts/lint.sh` | exit 1,基线问题,非本分支引入 |
| 改动文件单独走 stdin 过 SwiftFormat / SwiftLint | 均 exit 0 |
| `sh scripts/doc-audit.sh` | exit 0 |
| `sh scripts/check-arch.sh` | exit 0 |
| `sh scripts/affected-tests.sh`(只跑一次) | exit 0,通过 6、失败 0,含 `persistsAndMigratesTheLeftOnlyTop` |

受影响测试走的是文本匹配回落,只选了 `EdgeBarPlacementTests`。日志在 `/Users/aa00930/Documents/Learn/macos/NemoNotch/.worktree/test-defaults/build/test.log`。

**文件计数**(`EdgeBarPlacementTests*`):

| 时点 | `~/Library/Preferences` | `$TMPDIR` |
|---|---|---|
| 测试前 12:48:03 | 0 | 0 |
| 测试后 12:50:22 | 0 | 0 |
| 复查 12:51:32 | 0 | 0 |

**独立探针**(临时脚本,只写 `/tmp`,跑完已删),两组各 10 个绝对路径 suite:
- 只调 `removePersistentDomain`:10 个 42 字节 plist 全部留下。
- 再加 `removeItem`(本分支写法):0 个。进程内等 20 秒、退出后再等 20 秒,都没有被 cfprefsd 写回。

**证据边界:** 我没有跑改动前的测试代码,也没有往 `~/Library/Preferences` 写东西,所以"普通 suite 名会落在 Preferences"这一点是按任务给的事实采信的。我开跑前那里已经是 0 个。

## 审查清单

- [x] **判别剃刀**:断言一条没改,改的只是 suite 名和 defer。往返断言(读回 `floating`、旧字段迁移到 0.4)在存取全返回默认值时会失败,强度不变。没有新守卫,未跑 `mutate.sh`。
- [x] **证据纪律**:提交信息只陈述原因和改法,没有验证声明;运行结果以上面亲跑的为准。
- [x] **Swift 6 并发**:N/A,只有同步的局部变量。
- [x] **最小改动**:8+/2-,都能追溯到任务。
- [x] **错误路径**:断言失败照常报红,`#require` 保留。清理处的 `try?` 见第一条 P3。
- [x] **坑总目录对照**:共享 UserDefaults 那条坑是说单测宿主改写真实 app 配置,本改动用独立的临时路径 suite,不碰它。
- [x] **教训候选**:有,见下。
- [x] **文档同步**:无行为变化,AGENTS.md / README 不用改。
- [x] **bug 专项镜头**
  - 红到绿:只有一个提交,没有先行的失败测试。症状是测试自身的磁盘残留,没有便宜的测试目标,可按 AGENTS.md 的例外跳过。
  - 因果:根因是 suite 落点固定且清域不删文件,修法同时改了落点并删文件,对得上。
  - 旧口径清场:全仓 `*.swift` 里 `UserDefaults(suiteName:` 只有这一处,没有同类残留。其他测试用的是 `.standard`,即 app 自己的域,不会每跑一次多一个新文件。

## 教训候选

- `NemoNotchTests/EdgeBarPlacementTests.swift:96-104`:测试里用普通名字建 `UserDefaults(suiteName:)`,每跑一次会在 `~/Library/Preferences` 留一个空 plist,`removePersistentDomain` 删不掉文件。判据是 suite 名必须是临时目录下的绝对路径,并删掉 `.plist`。可以考虑在 `check-arch.sh` 加一条围栏,或登记到 `docs/guardrail-backlog.md`。
- `scripts/affected-tests.sh:141`:一个测试文件里有多个套件时,只跑与文件同名的那个,选中的类通过不代表整个改动文件都测过。
