# Code Review — feature/fix-hud-hook-crash

Reviewer: 独立评审会话(judge ≠ author,GLM 评审代理)
Date: 2026-12-03
Reviewed-Head: 82e098f
Verdict: APPROVED
Scope:  7 files changed, 596 insertions(+), 170 deletions(-)

```
AGENTS.md
NemoNotch/Services/CrashGuard.swift
NemoNotch/Services/HUDService.swift
NemoNotch/Services/HookServer.swift
NemoNotchTests/CrashGuardConcurrencyTests.swift
NemoNotchTests/HUDVolumeListenerTests.swift
NemoNotchTests/HookServerDeadlineTests.swift
```

## Findings

- P3 HookServer.swift:223-225 — deadline 改主队列排程后，主队列被长时间堵死时请求截止会延迟(极端下失效，如本次 HUD 风暴类事故期间)；取舍正确(global queue + `@MainActor` 闭包是必炸路径，2026-12-03 .ips 实证)，现有注释已说明，无需改动，仅登记为已知语义：截止是防慢连接保险，不是硬实时保证。
- 其余无。

## 审查清单(评审者逐项过,不适用项标 N/A)

- [x] **判别剃刀**：三个新守卫全部经 `sh scripts/mutate.sh` 变异验证有牙(我亲跑，退出码均为 0 = 变异被抓住)：①HUDService 注入“双注册系统监听”变异 → HUDVolumeListenerTests 3 红(exit 65);②CrashGuard 抹掉 `onWait()` 调用 → concurrentOtherThreadWaitsInsteadOfKillingOwner / concurrentRacersElectExactlyOneOwner 2 红(exit 65);③HookServer 把主队列改回 global(qos: .utility) → deadlineRunsOnMainThread / armedDeadlineFiresAndRetiresConnection 2 红(exit 65)。`starts...BindsWhenDeviceAppears` 断言“启动无设备仍挂系统监听”，旧代码该场景完全不监听，无默认值假绿。
- [x] **证据纪律**：测试提交 0400cb5 的 message 引用真实失败输出(`sh scripts/test.sh --only ...` exit 65,通过 1 失败 5,列出具体用例名)——第 4 级。我核对测试提交 diff 确认被测函数在测试提交时保持旧 bug 形状(AudioVolumeMonitor.start 仍每次注册系统监听且 rebind 不清理；scheduleRequestDeadline 仍走 global queue;dispatchSignal 仍忽略 threadID 且 onWait 为空)，红→绿可重放。修复后我亲跑 `sh scripts/affected-tests.sh` exit 0(22 类 93 用例通过，日志 build/test.log)。
- [x] **Swift 6 并发**：①HookServer——`@MainActor` 方法内构造的 DispatchWorkItem 闭包继承主隔离，排主队列执行断言通过，闭包内直读 `connectionDeadlines`/`retireConnection` 合法；与既有 `handlePermissionRequest` 的 `DispatchQueue.main.asyncAfter` 先例一致。②CrashGuard——`Atomic&lt;UInt&gt;` compareExchange(.acquiringAndReleasing) 选举 owner 正确;`handlingThread.store(0)` 在 `signal()` 注册前触碰(与 AGENTS.md 新增触碰纪律一致)；我用 objdump 核了编译产物：handler 路径(closure #1/#2/#3)只引用 time/nanosleep/open/read/lseek/write/close/posix_spawn/signal/sigprocmask/raise/_exit/pthread_self 与预分配缓冲 addressor,无 malloc 形状。③CoreAudio 回调 `DispatchQueue.main.async { MainActor.assumeIsolated { onChange() } }` 假设 main queue = main actor,成立。
- [x] **最小改动**：测试提交大改(488+)是重构出测试接缝(backend 注入 / dispatchSignal 提取 / armRequestDeadline 放开可见性)，每处可追溯到三个 bug 的回归测试需求(“造杠杆”哲学)；fix 提交三处修复各自只动根因行；docs 提交纯 AGENTS.md 三条新坑。
- [x] **错误路径**：registerDefaultOutputDeviceListener / bindVolumeListener 失败均 LogService.warn;stop() 同时清两个注销闭包(旧代码系统监听连注销句柄都没保存，纯泄漏——修复顺带补全);posix_spawn/open 失败落审计日志的既有路径未动。
- [x] **坑总目录对照**：AGENTS.md 三条新坑(82e098f)与代码一致——CrashGuard 并发信号纪律、Swift 6 DispatchWorkItem 隐式隔离、CoreAudio 系统监听“注册一次+保存注销闭包”。handler 触碰纪律的新措辞(含 Atomic 线程槽)与 install() 实际顺序核对一致。
- [x] **教训候选**：见尾部小节。
- [x] **文档同步**:AGENTS.md 已跟;README 无需动(纯内部崩溃修复，无用户可见功能变化)。
- [x] **bug 专项①红→绿**：成立(见证据纪律条；测试提交早于修复提交，且测试提交时三个被测函数均为旧实现)。
- [x] **bug 专项②因果对应**：四个事实全覆盖——事实 2(三 utility-qos 线程命中 `closure #1 in armRequestDeadline`)↔ global(qos:.utility) 排程的主隔离断言，修复=主队列；事实 3(监听注册日志 1~2ms 刷爆 7 文件)↔ 2^N 重复注册，修复=生命周期一次+保存注销；事实 4(Thread 2 停在 CrashGuard `read()`、Thread 7 在 `_sigtramp`、crash-restart.log 未写入)↔ 并发线程立刻 SIG_DFL+raise 截杀正读状态文件/即将 posix_spawn 的首发线程，修复=原子选举+有界等待。全部是修根因，不是绕症状。
- [x] **bug 专项③旧口径清场**:`rg "只处理第一个致命信号|handling = |DispatchQueue.global.*asyncAfter"` 全仓零命中；docs/experience-playbook.md 中的 CrashGuard 段落是历史战例叙述，与新口径无冲突。
- [x] **门禁亲跑**(本会话真实退出码):`sh scripts/lint.sh` exit 0(仅存量 warning,无 error);`sh scripts/doc-audit.sh` exit 0;`sh scripts/check-arch.sh` exit 0;`sh scripts/affected-tests.sh` exit 0(93 通过 0 失败)。
- [x] **同款隐患排查**：全仓其余 5 个 DispatchWorkItem 使用点核查——EdgeBarIntent、BadgeViewModel、PermissionFlowController 走主队列，NowPlayingCLI 是非隔离类(`@unchecked Sendable`,非 @MainActor)闭包无隐式隔离，均无同款炸点。

## 教训候选

- HookServer.swift:213-225 —— 判据：**`@MainActor` 上下文里构造的 `DispatchWorkItem` 一律只许主队列排程**(隐式隔离继承在全局队列入口必炸 SIGTRAP);全仓已核查合规，判据已进 AGENTS.md,无需再硬化。
- NemoNotch/Services/HUDService.swift:408-424 —— 判据：**CoreAudio 系统级属性监听(kAudioObjectSystemObject)注册必须幂等且保存注销闭包**；已进 AGENTS.md。
- 无其他。
