# NemoNotch — AGENTS.md

> 精简版(2026-10-20):只留**操作必需**与**防错提示**(不变量 + 实测坑)。功能如何工作的完整叙事在 git history 与 `docs/experience-playbook.md`。往本文件加内容遵循同一原则:只写坑与不变量,不写功能说明书;历史复盘别写成会撞 `doc-audit` 检查的现在时断言。

## 项目速览

macOS 刘海工具:媒体控制 / 日历 / AI CLI 监控(Claude Code、Gemini、opencode、zcode)/ 多 agent 监控(OpenClaw、Hermes)/ 防休眠。Swift 6 + SwiftUI,macOS only;依赖 CocoaLumberjack、KeyboardShortcuts、mediaremote-adapter(perl 桥)。

```
NemoNotch/
├── NemoNotchApp.swift   # 入口;AppDependencies 是组合根
├── Models/              # Tab、AppSettings、PlaybackState、MultiAgentMonitor…
├── Notch/               # 刘海 UI 核心(窗口/动画/EventMonitor;EdgeBar/ 子目录)
├── Tabs/                # AIChatTab = AI 会话 + agent 的合并列表(无独立 agent tab)
├── Services/            # 全部后台服务(@Observable)
├── Settings/            # Pages/ 每页一文件;SettingsComponents.swift 共享件
├── PermissionFlow/      # 拖拽授权引导
└── Helpers/             # PermissionCard、PerfProbe、MarkdownRenderer…
```

核心数据流:Service(`@Observable`)属性变化 → SwiftUI 自动重绘。

**Tab 只剩 overview / claude**(启动器、番茄钟、系统三个 tab 与其热键/设置页/徽章已整体删除,2026-11-01 用户拍板)。`enabledTabs`/`defaultTab` 按 rawValue 持久化,老用户 UserDefaults 里残留的 `launcher`/`pomodoro`/`system` 靠 `compactMap(Tab.init(rawValue:))` 静默忽略——**别给 Tab 加 force unwrap**;磁盘上的旧 tasks/history 文件刻意不删不迁移。通知权限的**请求入口**(`NotificationPermissionMonitor.request()`)原只在已删的番茄钟设置页里,已挪到提醒页「等待提醒」栏:开关打开且未授权时显示 PermissionCard(仍只在用户动作处请求)。

## 构建与发布

- **"build" 永远指 `./build.sh`**(arm64 默认 / `--x86`)。脚本最后一步**部署**:退出运行中的 app、替换 `/Applications/NemoNotch.app`、重启。裸 `xcodebuild build` 只写 DerivedData、不碰 /Applications,读作"我的改动没生效"。**不要自己 copy/move/install**——脚本已做。`xcodebuild` 只用于检查(编译 / test)。
- 本机无团队证书时 `xcodebuild` 需 ad-hoc 签名参数(`test.sh` 已带):`CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="" PROVISIONING_PROFILE_SPECIFIER=""`。签名报错会掩盖真实编译错。
- **本地部署自签(fail-closed)**:`build.sh` 用自签身份 `NemoNotch Local Code Signing`(`scripts/make-signing-cert.sh` 创建,登录钥匙串)——ad-hoc 每次重建换 cdhash,TCC/Keychain 授权会全丢。pre-flight 用 **codesign 签探针文件**验证身份,缺失响亮失败、**绝不静默回落 ad-hoc**;逃生 `NEMONOTCH_SIGNING_IDENTITY=-`。**存在性检查不要用 `security find-identity -p codesigning`**——该过滤器隐藏无信任设置的自签证书(实测导致证书双重导入 + codesign ambiguous,要按 `-Z` 哈希清理)。CI 发布 DMG 与 test bundle 刻意保持 ad-hoc(无公证的自签在 Gatekeeper 面前与 ad-hoc 等价)。`doc-audit` 断言身份名同时登记在 build.sh 与本手册——改名要脚本、手册、证书三处一起换。
- **版本号构建时注入,不存 pbxproj**:pbxproj 的 `MARKETING_VERSION`(1.0)只是本地占位,**别改**;`build.sh` 用最新全局 `vX.Y.Z` tag 覆盖,release workflow 用 pushed tag。
- Release:改动全部进 main → 打 annotated tag `vX.Y.Z`(打在 PR 合并提交上)→ `git push origin <tag>` → Actions 出双架构 DMG(`build/NemoNotch-<arch>.dmg`)。main 只经 GitHub PR 收 develop(钩子拦本地 merge)。

## Git 流程与门禁

**绝不在 main 直提,也绝不在主检出直提**;一切开发走 `git feat <name>` 建的 worktree(嵌套在 `.worktree/<name>`,被 `.gitignore`/`.swiftlint.yml`/`.swiftformat` 三重排除——缺一处嵌套副本就被全仓 lint 扫、被 `git add -A` 暂存成嵌入仓库)。

1. `git feat xxx`:先拉最新(本地 develop 纯落后 origin 时 `--ff-only --autostash` 快进;分叉则警告留在本地;主检出不在 develop 则跳过拉取),再从刷新后的 develop 建 worktree(**get-or-create**:进行中的 worktree 指路复用、孤儿分支自动挂回,重跑不报错)。
2. 在 worktree 里干活、提交。
3. `git feat-done xxx`:先 merge-tree 冲突预检(秒级探针链首——冲突时分钟级门禁全不跑;探到冲突干净退出,主检出不进半合并态)→ 文档对账门禁(秒级 grep;`NEMONOTCH_SKIP_DOC_AUDIT=1` 逃生)→ plan 全勾门禁(本分支动过的 plan 文档不许有裸框,`NEMONOTCH_SKIP_PLAN_AUDIT=1` 逃生)→ 架构围栏(秒级,见下;`NEMONOTCH_SKIP_ARCH=1` 逃生)→ 评审门禁(代码/scripts/hooks/CI/.zcode与.claude(技能、人格、工作流) 改动须有**已提交**的 APPROVED 记录,纯文档自动跳过;缺记录时自动生成模板;`NEMONOTCH_SKIP_REVIEW=1` 应急)→ 再在 worktree 跑单测(Swift 变更才跑,全量新鲜短路:worktree 的 `build/test-head.txt` 记录最近一次**全量**绿测的 head、等于当前 head 时跳过重跑——`test.sh` 仅全量跑写锚点,`--only` 子集不写,防子集结果顶替全量兜底;`NEMONOTCH_SKIP_TESTS=1` 逃生)→ 自动 stash 主检出脏状态 → `--no-ff` 合回 develop → 恢复 stash → 拆 worktree → **自动 `push origin develop`**(用户拍板 2026-11-03:合并即同步 origin,不再等开口;先 fetch 比对,**分叉时绝不自动 pull**——`branch.develop.rebase=true` 的裸 pull 会把本地 `--no-ff` 合并线性化重写并推上去(2026-11-02 实案),只响亮给出 `merge origin/develop && push` 的人工对齐命令;远端不可达/推送失败同样只响亮、退出码非零、合并不回滚;`NEMONOTCH_SKIP_PUSH=1` 逃生)。
4. post-merge 钩子在主检出对 develop 收到 feature/hotfix 合并时自动跑 `./build.sh`(=自动部署);`NEMONOTCH_HOOK_DEBUG=1` 干跑。构建失败响亮但不回滚合并。
5. `git feat-list` 列 worktree;`git feat-gc` 清已合并进 develop 的本地 feature/hotfix 化石分支(只 `-d` 删已合并,未合并的列出不动;worktree 在用的跳过——**刚建未提交的分支与 develop 同指针,会被 `--merged` 列出**,靠这层过滤保住,实测踩过)。细节 `docs/git-worktree-workflow.md`。

**Judge ≠ author(已机械化)**:改动触及代码/scripts/hooks/CI/.zcode与.claude(技能、人格、工作流) 的 feature,合并前必须有 `.reviews/<name>.md` 评审记录且 **Verdict: APPROVED**——由**未参与开发**的会话/子代理填写(`sh scripts/review.sh <name>` 生成模板与审查清单:判别剃刀/证据纪律/Swift 6 并发/最小改动/错误路径/坑总目录对照/教训候选)。feat-done 的评审门禁检查记录(纯文档 feature 自动跳过;`NEMONOTCH_SKIP_REVIEW=1` 应急)。评审记录随分支提交 = 永久证据链。CI 绿 / lint 绿 / 构建成功是**信号不是判决**。**判决新鲜度(已机械化)**:评审记录须含 `Reviewed-Head:` 行(评审时的分支 head 短哈希,review.sh 模板自带);feat-done 门禁自动核对它与最近一次非 .reviews 提交的 head——评审后 rebase/重写即拒绝,补审后更新该行才能合。**评审 prompt 不带实现思路**:派评审会话时只给 diff、AGENTS.md、worktree 只读权——**别把 plan 文档/实现笔记/设计讨论塞进 prompt**(干净上下文最现实的泄漏口;给了,评审员看到的就是"作者已经想好的理由",第三方性退化成自我辩护)。

**钩子(每 clone 跑一次 `sh .githooks/install.sh`;副本会自检——`git feat`/`feat-done`/`feat-gc`/`pre-commit` 启动时经 `.githooks/freshness.sh` 逐字节对比 `.githooks/` 源与已装副本,不一致自动重装并中止本次让你重跑;`freshness.sh` 自身不复制,检查器永不过期。改源不重装 = 静默跑旧代码、排障盯一份没在执行的源文件——这是它存在的理由。在 worktree 里开发 hooks 自身时 `NEMONOTCH_SKIP_FRESHNESS=1` 跳过):**
- `pre-commit`:拦 main/master 直提;拦主检出直提(唯一例外:带着 `MERGE_HEAD` 收尾冲突合并);对 staged `*.swift` 跑 lint 门禁;对 staged `*.xcstrings` 跑 `scripts/xcstrings.py format` 归一化。
- `pre-merge-commit`:main 上拦一切合并(只走 PR);develop 上只许 `feature/*`、`hotfix/*`(或 origin/develop 自同步)。
- 配置:`pull.ff=only`、`branch.develop.rebase=true`、`branch.develop.mergeoptions=--no-ff`。紧急逃生 `--no-verify`。

**Lint 门禁**:`scripts/lint.sh` = SwiftFormat(格式)+ SwiftLint(分析,只有 error 级拦提交)。pre-commit 以 `--staged --fix` 跑:SwiftFormat 自动修并重新暂存(同时有未暂改动的文件只检查,防部分暂存泄漏);缺工具**拦**而非跳过(无假绿)。手动:`sh scripts/lint.sh [--staged] [--fix]`。

**文档对账门禁(`scripts/doc-audit.sh`)**:成对断言机器对账代码与手册——HookServer 传输(代码 `NWListener` ↔ 本手册 `127.0.0.1 TCP` 标注)、`INFOPLIST_KEY_*` pbxproj 双配置、worktree 三重排除、`CLAUDE.md → AGENTS.md` 符号链接、签名身份名、**手册引用的脚本路径必须存在**(scripts/ 与 .githooks/ 精确路径;根目录裸名须在仓库根 / scripts/ / .githooks/,或是 Swift 源码里出现的运行时产物——`hook-sender.sh` 由 HookInstaller 生成不在仓库)。**在 feat-done 合并前与 CI(push/PR 到 main/develop)各跑一次**——漂移要在部署前抓,不是 push 后等 CI 变红。**事实(传输/布局/数字)变了,代码、手册、断言三者必须同一提交改**——这个强迫同行就是门禁存在的目的;起因是 HookServer 从 unix socket 迁到 TCP 后手册漂了 5 个月才被抓到。

**架构围栏门禁(`scripts/check-arch.sh`)**:坑总目录里"机器可判定"的不变量的秒级检查(octok-platform 围栏舰队借鉴,2026-10-27)。两档:**A 档全仓扫描**(校准到零命中才上线:ScriptingBridge 复活 / `proc_pid_rusage` / UI 直读 store 原始会话字典 / `kSecReturnData` 文件允许清单)与 **B 档只拦本分支 diff 新增行**(条件 opacity 隐藏、`repeatForever`——存量使用不追,新增需行尾 `// fence: allow` 显式豁免,豁免写在代码里评审看得见)。注释行全局跳过。**加规则四规矩**(规则与"为什么"同住):规则头注释写 why 指针(拦什么/哪次事故/AGENTS.md 条目);A 档校准不到零就降 B 档或不上线(会假红的警报会被学会忽略);出生必须 `--selftest` 全绿 + 注入违规见红一次;规则仍是"一个模式"时住 check-arch 单文件(引擎共享勿拆散),长出 AST/baseline 需求或总数 >10 条才毕业为独立脚本并登记进 check-arch——feat-done 只认 check-arch 一个入口。`--all` 全仓体检(B 档信息性列举);`--selftest` 模式自测,不命中样本必须取自真实易误写形状。feat-done 与 CI 各跑一次。

## 测试

- 单测在 `NemoNotchTests/`,用 **Swift Testing**(`import Testing`、`@Test`、`#expect`),新代码不要用 XCTest。
- 只测纯逻辑(parser、编码、状态机);ScriptingBridge/AX/NSWindow 集成测试跳过(要真权限,CI 不稳)。
- **跑测试用 `sh scripts/test.sh`**(不是裸 xcodebuild——它带本机 ad-hoc 签名参数;`--only <Class>` 支持逗号列表;全量输出写 `build/test.log`)。**影响面测试选择已硬化(两级,2026-11-03)**:feature worktree 里用 `sh scripts/affected-tests.sh`——一级:编译器索引闭包(`scripts/index-affected.swift`,dlopen 工具链 libIndexStore 读本 worktree DerivedData 的索引;改动文件→**传递**引用闭包,a 引 b、b 引 c→c b a 全选→∩ `NemoNotchTests/*Tests.swift` 为类;索引须含测试记录——只 `xcodebuild build` 过的 worktree 没编测试目标→exit 3 走二级,跑一次测试自愈);二级(回落):改动文件→顶层符号→测试引用的文本映射,原实现保留。共同出口:映射为空回落全量(宁多跑不漏跑;健康闭包为空也全量,v1 不信空);**禁手挑 --only 类名**(--only 选错类的假绿出过实案;ripwire --affected 对 Swift Testing 宏测试解析不了,tests=0 实测,故自建映射)。**报告测试结果必须引脚本的退出码和日志,绝不凭记忆复述"过了"**。
- `feat-done` 合并前在 worktree 跑单测——合并即部署 /Applications,测试必须先于部署。
- **冷启动宿主崩溃有界重试**:仅当「非零退出 + 0 个用例执行 + 日志含崩溃特征(`Early unexpected exit`/`Test runner exited` 等)」同时成立才重试一次(首次日志存 `build/test.log.crash1`)——真失败/编译错误绝不重试,不给真失败擦粉。`NEMONOTCH_TEST_NO_RETRY=1` 关;特征词待抓到真实崩溃日志后校准。
- **判别剃刀(假测试判据)**:每个测试必须以具体输入调被测单元、断言字面输出或可观察副作用。问:*被测代码到处返回默认值,这测试还能过吗?*能过就没有鉴别力。不可接受:只断言"调用发生了"、自指期望(`#expect(f(a)) == f(a)` 形)、钉手写常量。**断言面选在边界**:单元的契约是"发出去的东西"(hook 回包、store 落库、渲染结果)时,断言发出的内容而非发起方的返回值——返回值对「发错了但仍成功返回」天然无感。例外:跨表关系断言。范例:`CompletionDetector`、`BadgeGrouping` 等纯 fold 测试。
- **修 bug 先落失败测试**:回归测试单独成 commit(或 feature 首个 commit),提交信息里引用真实失败输出(red→green 可重放)。没有便宜本地测试目标才可跳过。
- **变异验证 `sh scripts/mutate.sh <file> <orig> <repl> [--only <Class>]`**:注入字面变异、要求套件变红。红=守卫有牙(exit 0);绿=**变异存活,守卫没牙**(exit 1);0 个测试跑=过滤/接线错误(exit 2)。文件必然恢复(trap 保护,Ctrl-C 也恢复原字节)。每个新守卫/新测试先这样验证再信。
- 新功能**不强制 TDD**(已定,勿重议):盲审数据显示质量无差、token 成本 3–8.5×;上面的失败测试规则已覆盖证据真正重要的场景。纯重构/文案微调**不产新测试**,守绿即可(别为合规凑数)。

## 架构不变量(AI / agent)

```mermaid
graph LR
    CC["claude / gemini / zcode CLI"] -->|"hook-sender.sh"| HS["HookServer<br/>127.0.0.1 TCP"]
    OC["opencode"] -->|"nemonotch-notify.ts 插件 POST"| HS
    HS -->|"routeEvent"| PR["ClaudeCodeService / GeminiProvider / OpencodeProvider / ZcodeProvider"]
    PR -->|"upsert / mutate / mutateOrCreate"| ST[("AISessionStore — 唯一会话真相源")]
    ST -->|"sortedSessions / activeSession / sessions(for:)"| UI["AIChatTab / 徽章 / 边栏"]
```

- **AISessionStore 是唯一会话真相源**(`@MainActor @Observable`,归 AICLIMonitorService 所有):provider 只经 `upsert`/`mutate`/`mutateOrCreate` 写入,**UI 只读 `sortedSessions`,绝不碰 provider 内部状态**。加 provider = 往 store 写,UI 零改动。store 缓存 `sortedSessions`(每次突变重建);`mutate`/`mutateOrCreate` 在 phase 变化时统一写 `phaseChangedAt`(一个写点,所有读者免费)。
- **事件来源归属是坑**:外来 opencode 插件可能抢跑 POST 未标 `cli_source` 的 Claude 形状事件。两道防线:`mutateOrCreate` 让调用方的 `cli_source` 权威(`session.source` 是 var,每次 mutate 重指派);`routeEvent` 把 session id 以 `ses_` 开头的无主事件归 opencode、`sess_` 开头归 zcode,再走 Claude 兜底。没有它们 opencode 会话会顶螃蟹图标。
- **按源监控开关是服务层总闸**(2026-11-13):`claudeEnabled` 等五个开关 = 路由丢弃(含无主事件 claude 兜底)+ 停发现(record 轮询/transcript watcher——watcher 回调绕过路由闸,不摘会把清掉的会话从磁盘复活)+ 卸钩 + **静默清源**(CompletionDetector 先 `forget`、store 后清,消失绝不读作 sessionLost;attention 刻意不豁免——自然 retract 正好撤走已显示的审批卡;hermes 的 agent 走 `forgetAgentKeys`)。入口唯一:`setMonitoring(_:for:)`/`setHermesMonitoring(_:)`。`handleServerReady` 自愈只对开启的源装钩(曾无条件复活已卸载的 claude/gemini 钩)。**禁用源的会话根本不进 store,UI 层不做按源过滤**(BadgeViewModel 过滤层已删——每个显示面各装各的闸,漏装一条链就会漏弹卡)。加总闸时**枚举该数据面的全部写入者**(路由/发现轮询/watcher/in-flight 异步回调迟到落地/不经 store 的旁路 registry·FSEvents——hermes 启动 connect 漏闸就是清单漏项,评审 2026-11-13 抓出);启动路径的条件**读用户意图开关,别拿磁盘事实(isInstalled)当开关**——外部把磁盘状态改回去时它会复活监控。
- **上下文窗口解析顺序**(`ModelContextWindow`,UI 同步调用,勿改成分层破坏):(1) 硬编码表(真相源,永不被覆盖);(2) Claude 家族表(裸 id 前缀匹配,点当横线、剥 Bedrock/Vertex/日期后缀;未列出的 Claude id=200K,`[1m]` 后缀=1M);(2.5,在 overlay 之前);(3) OpenRouter overlay(**无鉴权**公共目录,只填表没有的空白,冲突时表赢);(4) default。overlay 在 `Mutex` 里,启动 `warm()`(UITestMode 跳过),盘缓存 TTL 3 天,fetch 失败吞掉。**Claude 1M 升级粘性**:`limit(for:observed:)` 一旦最新调用超出了表列窗口就升 1M,并按模型记住(`upgradedContextModel`)——provider 必须先写 token 再写 model(didSet 联动),否则 `/compact` 缩回 prompt 后又掉回 200K 误报 75%。**什么算 context**:Claude = 最新主模型调用的 `input + cache_read + cache_creation`,跳过 `isSidechain` 与 `<synthetic>`(它们仍计入 token 总数,只是不换 context/model);Gemini = 只算 `input`(其 promptTokenCount 已含 cached,再加就双计)。
- **多 agent 监控走注册表**:OpenClaw/Hermes 实现 `MultiAgentMonitor`,收进 `AgentMonitorRegistry`;统一读 `installedMonitors`/`activeAgents`。加监控 = 一次 `registry.register(...)`。agent 与 AI 会话在 `AIChatTab` 一个列表合并渲染。
- **Usage quota:Claude 零凭证(2026-10-28 拍板,EDR 告警归零)**——Claude 配额只读 claude-hud 写的快照 `~/.claude/usage-snapshot.json`(claude-hud 配置 `display.externalUsageWritePath` 必须是**绝对 .json 路径**,`~` 前缀静默不生效);新鲜度双信号(评审批注修正:仅 updated_at 会把已滚动窗口当新鲜数据再显 ~4.5h):**任一 tier 的 resets_at 已过 → `snapshotStale`**,`updated_at` 超 5h(`claudeSnapshotFreshInterval`)只作 resets_at 为 nil 的兜底,缺文件 → `snapshotMissing`,读失败(EACCES 等)→ `.parseError` 带 errorMessage 不误导用户去配置;60s 刷新日志只记状态迁移(`lastClaudeQuotaLogState`,防刷屏);启动 best-effort 删除遗留明文缓存 `~/.NemoNotch/claude-cred.json`。**Codex/Gemini 配额路径保持现状是同一次拍板,一行不动**(zcode 已于 2026-11-13 跟随 v2,见上):Codex 凭据**文件优先**(`~/.codex/auth.json`),自动路径用 attributes-only 探测、绝不自动弹窗;授权按 cdhash 记;**只有 `errSecItemNotFound` 才忘授权**(`errSecInteractionNotAllowed` 保留——ad-hoc 的 ACL 信任跨睡眠失效是暂时态)。Gemini 凭据是明文文件**无 Keychain**,永不走 Authorize 按钮;client_id/secret 运行时从 gemini-cli 自带 JS 里提取(`GeminiOAuthClientLocator`,可能在子进程跑,**绝不硬编码**,Google 轮换密钥不能弄坏我们);刷新的 token 原子写回 `~/.gemini/oauth_creds.json`。zcode quota 走 `zcodeBearerToken()` 优先级:coding-plan api-key(`enc:v2:os:` 格式,key=钥匙串原始 32B **不过 SHA256**——v1 才 hash;前缀指纹=SHA256(key).hex 前 24 位可自校验;钥匙串条目 service=`ZCode Credential Encryption`、account=SHA256(凭据路径).hex,静默读 ACL 拒绝即 nil 绝不弹窗;ACL 未授时配额卡走 Codex 同款 **Authorize 按钮**——用户动作唯一交互读,cdhash 门控 grant,瞬时失败保留授权)→ 遗留明文 `oauth:bigmodel:access_token`(CLI 已不刷新,过期即 401);不可用时回落本地 sqlite 统计(`SQLITE_OPEN_READONLY`,主线程外)。API 响应 code!=200 是 `.expired` 带 msg(2026-11-12 起 401 被「parse failed」掩盖十余天的教训),tier 按实际返回渲染(实测 coding-plan 响应无 seven_day)。调 BigModel API。服务 60s 节流 + 5 分钟定时器,`resets_at` 解析要健壮。
- **opencode**:无 shell hook,靠自带插件 `~/.config/opencode/plugin/nemonotch-notify.ts`(OpencodePluginInstaller 安装)POST HookEvent 到 HookServer。**审批超时语义按 cli_source 分**(已单测):Claude 120s 后 fail-close 拒绝(未答的 hook 会永远阻塞 CLI);opencode 桥 600s 后答"无决定"(此时用户 TUI 对话框还在,拒绝等于替用户拒工具)。代答回答在 opencode 内部经其 client API 应用,只发 `once`/`reject`,**绝不落持久规则**;插件输入没带 client(未知版本)就跳过应用,TUI 仍是决定者。
- **zcode**:无插件——hook 是 Claude 形状,直接走 hook-sender.sh → HookServer;`$ZCODE_SESSION_ID`(及父进程匹配兜底)在 Claude 分支**之前**判,标 `cli_source: "zcode"`。配置在 `~/.zcode/cli/config.json`,hook 嵌在 `hooks.events.<Event>` 且有兄弟 `hooks.enabled` 开关(HookTarget `.zcode` 的 `usesNestedEventsContainer` 处理形状差异)。token 回填读 CLI 自己的 sqlite(`model_usage`,每会话 3s 节流、主线程外):GLM 的 `input_tokens` 已含 cache 读,context = 最新请求的 `input + cache_creation`(cache_read 超过 input 时再加)。zcode **不发 Notification 也不发 SessionEnd**(只有 SessionStart),结束会话靠 stale 超时回收;`PermissionRequest` 刻意不注册(CLI 无代答 API,notch 侧审批不在范围)。**跳转宿主**:zcode-cli 与 zcode-host-local-1 都住在 `ZCode Helper.app`(bundle `dev.zcode.app.helper`,activationPolicy `.accessory`),激活它们屏幕上无任何变化;`AppActivator.hostAppPID` **两级**:最近的 `.regular` 祖先优先(一路爬到 ZCode 本体 `dev.zcode.app`);一个 regular 都没有时回落最近的任意 app(隐藏 Dock 图标的终端本身是 `.accessory`,只认 regular 会把它整个丢掉),但**排除本进程**(聊天气泡的 CLI 是 NemoNotch 的子进程,跳到自己没意义)——曾停在 helper 上,toast 点击/边栏 Go 对 zcode 都「没反应」(2026-10-30 实测进程链)。
- **聊天气泡**:直跑用户自己的 `claude` CLI(每 turn 一个进程,`--resume` 续)。子进程会触发用户已装的 hook,所以气泡会话是 store 的一等公民(刘海、权限、代答全共用既有机制)。GUI 起的进程没有 login-shell PATH,**runner 要探测已知安装位**( `~/.bun/bin/claude` 优先)。流式解码**未知行必须忽略**(CLI 新字段不能弄死读端)。v1 限 Claude 后端;第二后端的接缝是 `ChatTurnRunner`。
- **等待提醒**(`WaitingReminderMonitor`):审批等待超阈值发一次系统通知、**答了即撤回**。30s tick 必须保留——阈值会在 store 无变化时被跨过,纯观察永远烧不起来。`waitingForInput` 刻意不提醒(那是完成一轮,不是求救)。默认关(提醒天生烦人,严格 opt-in);未授权绝不请求。UITestMode 跳过。
- **锁屏 AI 面板**:窗口在 `CGShieldingWindowLevel()` **且** SkyLightWindow 的 `delegateWindow` 把它挪进锁屏级私有空间——两机制缺一不可。硬规则:**每窗只 delegate 一次**(`hasDelegated`);**绝不 release 已委托的窗口**(保活、只 orderOut,否则下轮排序周期可崩 WindowServer 连接);锁定期间 500ms 自检重呈现(系统过渡会丢面板)。面板 display-only(`ignoresMouseEvents`)——锁屏属于系统,审批在 CLI 自己的 TUI。`shouldShow` 纯函数:waitingForInput/idle 不算"在跑"。锁检测三层(分布式通知 + sessionDidBecomeActive + 锁定中 500ms 轮询)都喂同一个幂等 `setLocked`。**Swift 6:`Notification` 不是 Sendable——分布式通知 block 里先取值再 hop MainActor**。UITestMode 不建 controller(截图运行不许有东西盖屏蔽层)。

## Notch / Edge Bar / 完成闪光:不变量与坑

### Edge Bar

- **边栏拥有 AI 会话**:边栏开启(`aiStatusFabEnabled`)时**每块屏**的刘海都撤 AI 徽章/AI 辉光/AI tab 自动选中(纯函数 `BadgeItem.sessionItems(edgeBarShown:isEnabled:)`,有单测)。全屏一致是拍板行为(按屏隐藏的版本上线过又被撤,"一个组件两种行为")。agent 不在边栏上,徽章/辉光/自动选中保留。
- **审批卡自动弹出**(`EdgeBarAutoCard` 纯决策,已单测):会话进入 waitingForApproval 的那一拍,栏**自己开**、该行卡直接弹出——**无阈值**,CLI 在 hook 处被扣住干等。已开栏时只在当前卡不是审批卡时夺卡(审批先到先得)。自动开的栏**被审批按住**(`holdsBarForApproval`):光标划过/离开都不折(顺手划一下把提问带走曾是用户实报 bug),答完最后一个审批才自行收起;拖拽折叠、Go/聊天气泡与特性关闭仍是显式退出。`waitingForInput` **永不强开栏**(轮次结束频繁,完成闪光已负责通知),只在栏开着且无卡时顶出自己的卡。配套坑:`PointerRelay.keep([])` 原来无条件发 `.exited`——自动开栏会在从未进入过的光标下重建 tracking area,那次重建若算作离开,刚开的栏立刻又被排程关掉;现在只有光标真的在栏上(`wasInside`)才算离开。zcode 不发 PermissionRequest,天然不触发。
- **多选问题(AskUserQuestion)从边栏直接作答**:`InteractivePrompt` 解析官方形状 `{questions:[{question,multiSelect,options:[{label,description}]}]}`(1–4 题 × 2–4 项,兼容旧顶层单题);应答走 PermissionRequest 的 **`allow + updatedInput.answers`**(evlat 在 2.1.285 实测:终端对话框关闭、answers 按问题**文本**作键、自由文本原样通过、多选拼 ", ",缺的题=未答)。铁律:**updatedInput 整包替换原始 input**——原始字段必须全量随行;**草稿不齐不发**(缺题到达 Claude 就是未答);只有 claude 走此通道(gemini/opencode/zcode 记日志留给各自终端)。UI:单题单选=点选项即答;多选/多题=打勾+发送(`AskAnswer` 纯决策,已测);拒绝=让 Claude 不问自走。`displayInput` 给出"问题 → A / B"单行摘要(刘海 AI tab 免费)。配套:拒绝按钮曾以白 10% 填充渲染在近黑卡上近乎隐形(用户实读成"只有允许"),已加白描边提亮。教训:**"协议不可行"的断言先查兄弟项目实装再下**——evlat 的 AskQuestion.swift 早把这条路实测铺好了。
- **选择 vs 拟合**:`chosenPlacement`(用户拍板,持久化 JSON `edgeBarPlacement`,只有拖拽会改写)与 `placement`(按当前屏幕拟合)分离——备用屏的拟合**永不**覆盖选择。放置屏按 `NSScreen.displayUUID` 记;屏没了回落内置屏;UI-test 既不读也不写。释放与每次重停靠都重拟合(`refitted`),分辨率/Dock 变了卡片也不会出屏。
- **拖拽的帧纪律**:拖拽的一切状态变更与窗口移动**同帧**落地——no-animation 事务(`EdgeBarController.instant`),其中 **`disablesAnimations` 是承重件**:它还要压掉视图的 `.animation(_:value:)` 和卡片的 transition 淡入(`animation: nil` 压不掉这些)。形态切换(停靠↔浮囊)两个方向都用 `.transition(.identity)`——**SwiftUI 用视图插入时的 transition 移除它**,插入之后再换 transition 无效。
- **三个买过单的坑**(改 hit-testing / 动效前必读):
  1. `.allowsHitTesting` **不**门禁 NSViewRepresentable 的事件——AppKit 把 mouseDown 派给最深的平台视图。不透明度隐藏层里的 NSView 覆盖件必须设 `NSView.isHidden`(它才真正退出 hit-testing 和 tracking area),否则静默吃掉面板点击。
  2. `.offset` 只挪渲染——卡片的 hit area 还留在布局位,不可见地盖住下面的东西(悬停卡的隐形 hit area 曾吃掉所有 chip 点击)。定位用 Layout(真位置)。
  3. `repeatForever` 在布局位置会变的元素上**出鬼影帧**(插值帧按过期原点渲染,FAB 曾四 chip 渲出五环)。连续动作用节拍(一次性 keyframe)或 Core Animation:`CABasicAnimation` 挂在自家 NSView 的子层(`hitTest → nil`),跟随视图布局且不花 SwiftUI。
- **非激活面板里 SwiftUI hover/tap 不可靠**(never-active app 的 non-activating panel):由 hosting view 的 tracking area 统一收事件、按几何解析行/头/卡片按钮(`EdgeBarController` + 纯 `EdgeBarMetrics`),hover 与 click 永不分裂。tracking area 重建时静止光标下会发出 enter+exit 对——**exit 要对着光标实测才信**;另每 0.25s 复查。
- 图标在环内画 **Shape 不用 Canvas**:Canvas 在固定窗高的第一环里蟹腿被裁(实测 0–1 排腿 vs 其他环 5 排,独立窗口无法复现),且 Canvas 每实例跑 0.15s 定时器。`EdgeBarCrab`/`OpencodeLogoShape`/`ZcodeLogoShape` 是 Shapes。
- 浮囊只能整体落在它打开的面板内休止(`capsuleRestRange` 包含测试)——否则光标落在面板外的部分会以 ~3Hz 折叠重开;拖运中按**当前**长度夹紧锚端(否则不足四会话的条永远够不到远端停靠)。开栏即静默 `refresh(force: false)`(60s 节流照常),控制器观察 `quotas`,开着时读数落地会让用量块原地长。
- **用量阈值提醒卡**(`QuotaAlertMonitor` 观察 + 纯 `QuotaAlertDetector`/`QuotaAlerts`/`EdgeBarAlertCards`,均单测;设置 → 提醒与动效,**默认关**,阈值 50–100 默认 80):窗口用量 ≥ 阈值发「超过阈值」卡,回落到阈值−5 以下发「额度已恢复」卡,卡**只由「知道了」撤下**。不变量:(1) `UsageQuotaService.setActive` 是视图生命周期(AI tab 可见才轮询),监控器**自带 5 分钟定时器**调 `refresh(force: false)`,别搭 setActive;(2) 每个 (provider, window) 最多一张卡、新事件顶旧卡,**卡 id 带 kind**(`alert:claude:5h:recovered`),exceeded→recovered 算新到达、会重开栏;(3) 开栏只在**到达边沿**(`knownAlerts` 对比),拖拽折起的栏不会被旧卡重开——悬停开栏/光标离开栏时 `reclaim` 把待确认卡顶回来(悬停的行卡优先,审批卡永不被顶);(4) 栏开着且有待确认卡即按住不折(`holdsBarForAlert`,不依赖 `autoOpened`),审批自动开栏的自动收起也要等卡清空;(5) 阈值改动/功能关/边栏关都清空状态重来(抬高阈值绝不误报「恢复」);边栏是唯一提醒面,关了就没有提醒。(6) 点「知道了」后**先收卡后折栏**:`deselect` 在栏仍开时记 `cardGoneBy`(0.2s),自动收起走纯 `EdgeBarAutoCard.closePlan`——有卡在退场先 `.waitForCard` 等退完再重判;`closeNow` 直折会跟卡片淡出同拍(实测动画冲突,任何"开着的栏上整卡消失"路径都适用);hover 离开的 0.25s 宽限天然已有序。

### 刘海本体

- **开合时序**:`makeKeyAndOrderFront`/`NSApp.activate` 与状态变更**同一 runloop turn**——动画时钟从事务 commit 起算,commit 前的活只推迟起跑,拖一 turn 才做就落进曲线中段。
- 热键开的刘海**不因鼠标移出而关**,直到:(a) 鼠标进过内容区一次;(b) 3 秒无进入;或 (c) ESC/热键/点外部(`HotkeyDismissState`)。
- 悬停路径**零延迟开**(光标一进闭合 hitbox 就开,快速扫过也开——设计如此);保护只剩两个:关合宽限 100ms(离开后复验光标仍在界外才收)、重开抑制 0.35s(任何关闭后 hover 不能重开,click 可以;防 ESC 关后光标还停在刘海上的弹跳)。
- 收起徽章**永不长第二行**:按图标身份分组折叠成镜像扇(左 logo 右状态,组内多于 1 只显计数),可见组上限 4,多的折进 +K。宽度按扇形实测张开量长(读去抖后的 `badgeCluster`,与扇同步动画)。
- **空集去抖 600ms**:agent 在工具调用间隙回 `.idle` 会把 `activeBadgeItems` 掏空一拍;非空更新 16ms 合并、变空延迟 600ms、窗口内来非空即取消。延迟走注入的 `DelayScheduler`(代际守卫),测试手动触发,不睡真时间。
- 胶囊(蓝牙/充电)只在 `effectiveStatus == .closed` 挂载,**共用一个挂载位**(`NotchCapsule.current`,充电优先,已单测)——换事件只换胶囊里按事件 id 键控的内容,不是两只胶囊同位交叉淡入淡出;弹开弹簧要等「已出现」与「已测宽」都到齐才起跑(否则弹簧瞄的是刘海宽、测量值事后瞬跳);刘海打开即 `hideCapsule()`。

### 完成闪光 / Toast

- **提醒只有四色,提醒只发"需要接手"的时刻**(2026-11-03 拍板原则:只有需要用户接手的才提醒;**颜色=接手原因,枚举=具体事件**,两者分开——余光分不清第五种色):green=完成回来看(Stop)/ amber=来决定(AskUserQuestion+ExitPlanMode)/ blue=来点允许(工具审批)/ red=来救火(agentError+apiError+sessionLost);色值唯一出处 `ReminderTone`(`Models/ReminderKind.swift`),环/辉光同源。**加 kind 只问「用户该怎么反应」映射既有 tone,不发明颜色**;日历/通知镜像/外部卡无 tone,彩虹环保留,但走 `handle` 的日历/蓝牙批次辉光随 **green**(到点=该行动了,最接近「回来看」档;旧 accent 橙弃用,拍板 2026-11-03 评审口径 6)。开关三独立互不越权:`completionFlashEnabled`(仅 green)/`attentionToastEnabled`(amber+blue,默认开)/`failureToastEnabled`(red,默认开)——**门禁在发射不在快照**(`handle` 里过滤;过滤快照会在开关打开时重放已消费的边沿)。信息类(开工/长工具/子代理/压缩/上下文水位)刻意不提醒,别加回来。
- **attention 卡与失败卡的边沿规则**:`AttentionDetector` 报进 waitingForApproval 的上升沿(幂等粒度同 `RingKind`:审批 ctx 变化不重发),卡键 `ask:<会话>`、sticky 不计时,**phase 离开 waitingForApproval 即撤**(答了/桥超时/终端代答都算;opencode 600s 桥=挂住硬上界)。`hitApiError` 是「**最后一条主链 assistant** 是否 `isApiErrorMessage==true`」而非粘性标志(2026-11-03 本机样本校准)——瞬时流错误重试成功不得误标红;Stop 时已标则完成边沿直接报 apiError,transcript 后到则 `fail:<会话>` 红卡 `toastQueue.demote` 跨键顶掉同会话绿卡(demote 只动同 `sessionKey`,日历/别家不动)。**仍活跃的单元从快照消失 = `sessionLost`**(检测器 prior 存骨架);`completesAs` 由快照时 phase 定:waitingForInput=turnDone/apiError,**其余(idle/ended)=sessionLost**——四家的降级边沿因此天然是红不是绿。**isActive 用 `phase.isActive` 不是 `status == .working`**——后者把等审批折成"不工作",每次 PermissionRequest 都误报完成(2026-11-02 日志实锤,守卫在 `ReminderSnapshotTests`,变异有牙)。降级豁免统一住 `StaleDemotion`(SessionPhase.swift):开着的工具/等审批/record 在管都不降。
- `CompletionFlashService` 观察 store + registry(纯 `CompletionDetector` 边沿检测),~2s 节流只管辉光不重放;toast 是刘海下方横排卡片(边框是 Core Animation 转的锥形渐变环(`CompletionToastRingView`,渲染服务器跑、app 进程近乎零 CPU;**别改回 SwiftUI `TimelineView`**——4 卡隔离 bench 两批 6 次 10.5–17.9% 单核(12.80/17.87/11.70、10.45/13.50/12.04;CA 版 0.00–0.02%),乘 5 分钟乘屏数),减弱动态效果时不转,面板随行空即拆;纯 `CompletionToastQueue`:**按会话一卡**(`CompletionItem.toastKey` = 会话/agent key,无会话的日历才退回按名;同项目不同会话——不论同 app 还是跨 app——各自成卡,只有同一会话再完成才就地刷新;按项目名合并曾让 zcode 完成被并进同目录 Claude 卡、看似「提醒没了」)、**栈式**:最多显示 4 张,新到的把最久未到达的挤进等待堆(不丢弃),显示中的卡被关/到期/移除时最近挤下的那张带满计时回来,等待中不计时,堆上限 20 只留最新(用户拍板 2026-10-31:「新的进来旧的没了」是 bug);5 分钟各自到期、悬停整排暂停离开重计满,已单测)。卡片首行右侧是「N 秒/分钟/小时前」(`shownAt` = 最近一次到达;从等待堆补回不重置——用户能看出它等了多久),用系统 `Text(.currentDate, format: .reference(to:))` 自动刷新,**别自己挂定时器/TimelineView**。AI 卡标题 = 本轮用户**亲手打的**提问(`UserPrompt`:先认 transcript 自带的 `isMeta` 标志——技能正文 `Base directory for this skill:`、斜杠命令展开、caveat、图片占位都带它,前缀黑名单只兜无标志的形状:`<task-notification>`/`<command-name>` 等 `<` 标签、压缩续接摘要、`[Image:`(带冒号;`[Image #1] …` 是用户粘图的真提问)、`[Request interrupted`;评审拿本机 300 份 transcript 抽样才抓到 isMeta 一类漏网;曾让标题显示 `<task-notification…` 不知所云,已单测),无提问才回落会话标题;Claude 解析是增量的,`firstUserMessage` 只在为空时写(旧代码每段都覆盖)。**toast 住独立的可点面板**(`CompletionToastWindowController`,非激活 + 几何解析点击/悬停,`CompletionToastLayout` 单测;点卡片 = 纯 `CompletionToastClick` 决策:有宿主就 `AppActivator.activate` 跳转再关卡(`.jump` 的激活走 `bringForward`:先 unhide、`activateAllWindows`;通知卡 `.open` 走 Launch Services,见下段。两路共用 `verifyFrontmost`:记请求结果、0.5s 后是否真成前台**与在屏正常窗数 `visibleWindows`**——「点了没跳」要能分辨系统拒绝 / 窗口最小化或在别的桌面 / **前台了但根本没窗口**,Mail 的 8 连 `accepted=true` 就是最后一种,只看前台看不出来)、无宿主只关卡、× 只关;跳转目标 `CompletionJump` **在完成时快照**,不点击时回查 store——卡挂 5 分钟,会话可能已被 stale 回收),不在全屏 glow 窗里——glow 窗是 click-through 的;面板层级 `.statusBar + 9` 压过刘海窗的整宽信封;行顶距刘海须让开 `hitboxPadding`(否则悬停卡片会开刘海,而刘海开的那块屏会藏起该行)。日历走完整闪光入口 `showCompletionFlash(items:)`;日历卡显示「时间 · 地点」+ 链接(`CalendarToastCard`,复用 `meetingURL`,已单测),链接快照进 `CompletionJump.tabLink`,点击走既有 `.jump` 路径打开、无链接只关卡。辉光与 toast **每块屏都显示**(用户拍板:只显主屏时在外接屏干活会漏看)。
- **通知卡(通知中心 → toast,`NotificationToastService`)**:没有读别的 app 通知的公开 API(`getDeliveredNotifications` 只返回调用者自己的),只读 usernoted 的私有 sqlite `~/Library/Group Containers/group.com.apple.usernoted/db2/db`(`record.data` 是 bplist:`app`/`uuid`/`date`/`req.titl|subt|body`),**绝不写**;要「完全磁盘访问权限」(无请求 API,走拖拽引导)。不变量(纯 `NotificationInbox`/`NotificationCard`,已单测):(1) 基线只在**第一次成功读**时种,且覆盖所有 app——读失败时种空基线会让授权后积压的几百条一次刷成卡;(2) 按 app 一卡(`notify:<小写 bundle id>`),bundle id **小写比较**(库里 `com.tencent.xinwechat` 与 app 自报 `xinWeChat` 不同);(3) 点击/×/到期 = 已处理(`onToastRemoved`),**被挤进等待堆不算**——卡在堆里等递补(堆满被丢时消息仍是未处理,随该 app 下一张卡回来);(4) 通知从通知中心消失时卡就地缩减**不重计时**(`replace(key:)`);(5) 独立开关 `notificationToastEnabled`(**默认关**,用户拍板 2026-10-30:卡片显示别的 app 的消息正文,开不开归用户),**不受** `completionFlashEnabled` 门禁(AI/agent/日历的闪光入口有那道门,通知卡走自己的 `showNotificationToast`),不触发辉光;屏幕共享/镜像时**照常显示、不做特殊处理**(用户拍板 2026-10-30,评审勿再提)。TCC 拒绝的错误码不止一种:无权限的读在 macOS 27 上报的是 `fileWriteNoPermission`,判「缺权限」要认所有权限类 Cocoa 码 + POSIX `EPERM`/`EACCES`(`classifyOpenFailure`,已单测)。轮询 2s stat 库与 `-wal`,变了才读(失败时每 tick 重试,授权后免重启生效)。Mail 只有其自身「新邮件通知」设置放行才会进通知中心(实测测试邮件零记录、系统日志无投递)。**点卡片走 `AppActivator.openApp` = Launch Services `openApplication`(Dock 点击语义:激活并发 reopen),不是 `NSRunningApplication.activate`**——后者只切前台不发 reopen,主窗口已关、进程还活着的 Mail 会"菜单栏切成 Mail、屏幕上没窗口",用户读成"点了没跳转"(2026-11-02 实测:8/8 次 `accepted=true` 且无 `did not take`,CGWindowList 里零 viewer 窗;`open -g -b` 发一次 reopen 窗口即出现)。
- **具文窗口陷阱:闲置窗口"闪光时再入屏"在非主屏可能永远拿不到渲染表面**。AppKit `isVisible=true`、CGWindowList `onscreen=true`、frame 分毫不差,但 WindowServer 里没有图像(`screencapture -l<id>` 报错、像素里零光晕);主屏同路径不受影响;创建即入屏则两屏都正常。排查可直接复用:`screencapture -l` 二分"窗口无表面"vs"被遮挡"。修法 = overlay 从消隐转可见时**重建**所有屏的窗口(节流合并不翻转可见性,无需重建);闲置仍 orderOut 省电。
- **窗口入屏动画是线程泄漏源(2026-11-12/13 实案,"每轮对话特别长"根因)**:macOS 27 上 `orderFrontRegardless()` 会让 AppKit 内部创建 `_NSWindowTransformAnimation`,并**在后台 user-interactive 队列上阻塞运行**;窗口拿不到渲染表面(显示器睡眠)时动画**永不完成**,线程永停——每次完成闪光漏一根,积累到 64 根(派发池上限)后 HookServer 的网络分发永远排不上队(表象「TCP 连得上、HTTP 永不回话」),CLI 每个 hook 都在挂等。不变量:**程序化入屏的覆盖窗一律 `animationBehavior = .none`**(CompletionFlashWindow 已设;再给这类窗口加 orderFront 必须带上);配套:hook-sender 健康探测必须带总超时 `-m 1`(`--connect-timeout` 只管连接段,管不住沉默服务器——模板在 HookInstaller,运行时脚本会被版本更新重写,别只改运行时文件)。用户拍板:屏幕关闭时闪光照常放(不设显示器闸)。
- **换出旧窗绝不能 `close()`**:close 的释放语义在 Swift 并发 job 的 autorelease 池里过度释放 → SIGSEGV(栈 = releaseUntil ← runJobInEstablishedExecutorContext,两次实锤)。纪律:`isReleasedWhenClosed = false` + 先建新窗、orderOut 旧窗、字典换引用靠引用计数析构;窗口操作别留在观察 Task 里(挪进普通 main-queue block)。
- **日历到期去重键 = startDate + title,不是 `CalendarEvent.id`**——模型每次 init 铸新 UUID,`fetchEvents()` 在 `EKEventStoreChanged` 时整体重建值对象。触发窗 = 提前量 ≤ now ≤ 开始后 2 分钟(远过期的从不补火);全天事件排除;同时的批量一次火;跨天滚动调 `CalendarService.refresh()`;开关按次判定(免重启生效)。

### 防休眠(KeepAwake / LidMonitor)

两个事实定全局:**合盖睡眠无视一切 IOPMAssertion**(只有 `pmset -a disablesleep` 这个 root 开关有效);**`SleepDisabled` 全局且重启后仍在**——安全网不是可选的。

- **所有权标记 + 对账**:`~/.NemoNotch/keep-awake.enabled` 记"是我们开的",写在 pmset 调用**之前**(中间崩溃下次也能认领)。纯函数 `KeepAwakeReconciliation` 的微妙点:**`pmset -g` 返回 nil 是"读不到",不是"关"**——只有确定的 false 才弃标记,否则永久忘记一个活着的 SleepDisabled 是我们的。`isOwned` 门禁退出恢复(用户自己 sudo 开的如实上报、绝不动)。启动**刻意不自动恢复**(否则每次启动弹授权框),只在菜单栏/设置里如实显示。
- **SMAppService(LaunchDaemon)路线实测被否**:ad-hoc 签名下 `register()` 成功、`status .enabled`、launchd 不拉起 helper、XPC 超时——**前两个都在撒谎**,只有 XPC 往返揭穿。若重走此路,可用性必须以实际 XPC round-trip 为准,绝不看 status。附带发现:审批绑 **bundle id 不是 cdhash**(重签不需要重批,与 Keychain 授权相反);换 helper 必须 `unregister()` → `register()`。
- **提权走 `osascript … with administrator privileges`**:命令串全硬编码(绝对路径,零插值)。用户取消 = AppleScript **错误号 -128**,不是消息文本(文本是本地化的)。代价是每次切换一个授权框。
- **外部改动检测**:远控/清理工具会重写电源设置顺带清掉 SleepDisabled。检测两通道(`com.apple.systempowermanagement.prefschange` Darwin 通知 + 10s 对账轮询),**刻意不自动恢复**(恢复=无人值守时弹授权框,诚实范围 = 检测→自纠 UI→记 `KeepAwakeEventLog`)。两个硬细节:通知在**新值到达内核之前**就发,复查跑 0/0.2/1/2.5s(单次读会错过);两通道在 `isBusy` 时**都压制**(我们自己的 osascript 写也触发同一通知,不压会把每次自切换误记为外部改动)。
- 轮询要便宜:真源读 `readSleepDisabledLive()` 直读 IOPMrootDomain 的 IORegistry 属性(µs 级、无子进程),`pmset -g` 只是兜底。副作用纪律:`turnDisplayOffIfNeeded` **只升沿触发**(每次 tick 都发 `displaysleepnow` 会在合盖状态下每轮重复熄屏)。
- 第二层 assertion 跟随**系统真相**(`isEnabled`)而非用户意图——不留与"系统是真源"不变量矛盾的隐藏状态;它只补篡改窗口(别的工具清掉 SleepDisabled 到我们检出之间),盖不了合盖(没有 assertion 盖得了);进程退出(哪怕 SIGKILL)系统即回收,退出路径无需额外处理;UITestMode 关。
- **关开关后补睡眠**:清掉 disablesleep 不会让已合盖的机器自己睡(会捂在包里发热)。纯决策 `KeepAwakeSleepNowDecision`:全输入非 nil 才睡(任何 nil 都不睡——无法确证就绝不睡);`AppleClamshellCausesSleep` 是内核对"合盖会不会睡"的权威判断,比手搓 `CGGetActiveDisplayList` 严。切换路径 2s 后复检(反悔窗口);退出路径立即查(延迟 Task 活不过正在终止的 app)。
- 退出:`applicationShouldTerminate` 返 `.terminateLater` → 恢复 → reply,**永远放行退出**(阻塞更糟);恢复失败/用户取消弹 NSAlert 给出遗留状态并提供复制 `sudo pmset -a disablesleep 0`;标记保留待下次认领。
- **LidMonitor**:`kIOPMMessageClamshellStateChange` 不导出给 Swift(C 宏),手算 `0xE0034100`(`err_system(0x38)|err_sub(13)|0x100`,已按头文件位布局核对)。当前盖态读同节点的 `AppleClamshellState` CFBoolean——**`ioreg -c IOPMrootDomain` 列不出该属性但 `IORegistryEntryCreateCFProperty` 读得到**,别用 CLI 下"不存在"的结论。外接屏时跳过(`CGDisplayIsBuiltin`)。`pmset displaysleepnow` 免 root。Darwin 通知收信用 `CFNotificationCenterAddObserver` 带 observer 指针当 context(不是 `notify_register_dispatch`——C 回调带不了非 Sendable self)。`deinit` 是 `isolated deinit`(Swift 6.2,IOKit 句柄是 MainActor 隔离的)。
- 盖事件日志走**独立文件** `~/.NemoNotch/keep-awake.log`(主日志实际保留 <2 天,见日志节),同格式时间戳可对表,512KB 自截断。**Release 的 dynamicLogLevel=.info,盖事件/跳过原因一律 .info**(排"事件没到"vs"到了被滤"必须能区分);`pmset -g` 读留 .debug(高频轮询不许每 tick 都打)。
- **A 开关(空闲不休眠)与第二层断言分持**:两份断言独立 ID、命名区分(`Idle Keep Awake` vs `Keep Awake`)——第二层跟随系统真相(补篡改窗口),A 跟随用户意图(设置键 `keepAwakeIdleEnabled`,默认关),语义不同绝不共用。A 的自愈在 `refresh()` 对账里(断言丢失即重建);重建无弹窗,与 B 的「刻意不自动恢复」不冲突——那条纪律的存在理由是"自动恢复=无人值守弹授权框",A 没有这个代价。
- **「谁在阻止休眠」面板**:`IOPMCopyAssertionsByProcess`(公开 API)**运行时字段比头文件文档多**——`Process Name`/`AssertStartWhen`/`AssertTimeoutTimeLeft`+`AssertTimeoutUpdateTime`(**Date,不是秒**)/`AssertionOnBehalfOfPID` 头文件全没写,字段集以 `ExternalSleepAssertions.swift` 头注释的 2026-11-13 实测为准,别按头文件下"不存在"的结论;归族按 `AssertionTrueType`(`NoIdleSleepAssertion` 是旧名)。细粒度的 `IOPMAssertionCopyMatching` 是私有 API 且符号未从 IOKit 导出(`nm -gU` 零命中,dlsym 不通),别试。

## 坑总目录

### SwiftUI 渲染与动画(实测:收起态子树让整机 CPU 22%、触发 cpu_resource 看门狗)

- **`opacity(0)` 不卸载视图**——整个子树活着并持续干活,每屏一份还要乘屏数。隐藏昂贵子树绝不许用 opacity/scaleEffect/frame(0),要**门控挂载**。
- **把隐藏改条件挂载时,进出场动画必须挪到 `.transition`**:状态绑定的 scaleEffect/opacity + `.animation(value:)` 对**插入**不生效(新视图没有上一值可插值,直接跳终态,曾整版"无缩放弹出")。`.transition` 是唯一描述插入/移除的机制,且会把视图持有到移除动画完——不需要手搓延迟卸载。
- **只要有一个动画在跑,ViewGraph 每帧重走整棵 display list**——与 `body` 频率无关(body 0.7/s 的全屏窗口照样贵;读一当二是这类 bug 要好几轮才找到的原因)。常挂的 `.animation(value:)` 绑高频服务属性 = 无论动画视图多小都全树逐帧走。
- **`.animation(value:)` 绑屏幕上真的会变的东西,不是上游数据**:耗时标签绑 0.5s 节拍的 position 而文本只按整秒变,一半动画同串空跑;绑格式化后的字符串直接减半。
- **`repeatForever` 停不掉**:赋新值(哪怕在 disablesAnimations 事务里)都不行,动画仍挂在属性上继续驱动;且它隐藏当前插值,只能重置(瞬跳)。用 `TimelineView(.animation(paused:))`——驱动停、末帧保持,值从 `context.date` 推导(无状态可丢相位)。注意 TimelineView 只看 paused **不看可见性**,挂载但不可见照样逐帧 tick——别与 opacity 式隐藏搭配。
- `repeatForever` 在布局位置会变的元素上出鬼影(见 Edge Bar 坑 3)。
- **常驻动画(收起态/长时挂载)一律 Core Animation,不用任何 SwiftUI 逐帧驱动**:`TimelineView` 能停能续但**跑着时**照样每帧全树重走——收起态媒体徽章的黑胶(TimelineView)+ 均衡器(背靠背 `withAnimation`,时长与间隔同区间 = 几乎无缝连播)放歌时主进程实测 ~23% 单核,改 CA 后同条件 ~1%(2026-10-30 `ps` 30s 采样,均值 1.2%)。现为 `VinylSpinner`(静态面 `ImageRenderer` 一次光栅化;相位走全局共享的纯 `VinylClock`——收起小盘与展开大盘是 matchedGeometry 两端、每次开合都重建,按实例各自从 0° 起转会让封面每次开合跳回正上方,评审抓到)与 `EqualizerBars`(每条独立 `CAKeyframeAnimation`)。按"一天活多久"分诊:只活几秒的 burst 可留 SwiftUI。
- 动画驱动方式对 CPU 是红鲱鱼:20fps 状态循环改 repeatForever、frame(height:) 改 scaleEffect,实测**零**改善(动画都还"在跑"),只有卸载有用。

### 窗口与 AppKit

- **屏幕重配崩溃族(根治,但纪律必须传下去)**:`didChangeScreenParametersNotification` 观察者**绝不能在通知派发栈内同步销毁/重建 NSWindow**(栈内无应用帧的 SIGSEGV,过度释放僵尸窗口;插拔屏/切模式/开合盖都触发)。重建永远 pending 标志合并 + `DispatchQueue.main.async` 推迟一 turn。附带:**NotificationCenter 的 block 观察者 `queue: .main` 在主线程 post 时可能同步执行**——别依赖它异步,自己显式推迟。
- **CrashGuard(兜底)**:致命信号 handler 自动重启(纯 `CrashRestartPolicy`:600s 窗 ≤3 次,120s 稳定清零)。重启子进程先 `P=$PPID` 轮询 `kill -0` 等**垂死进程真死透**(直接 sleep 会在旧例死透前 open,只是激活垂死实例),`open -a` 带三次重试、失败落审计日志绝不无声消失;handler 恢复 SIG_DFL 重发信号照常写 .ips。测试宿主/`--uitest` 跳过。**App Nap 会无限期推迟 120s 清零定时器**(mach uptime;实测同一二进制用户不在场就连漏 3 晚)——无害:600s 窗读挂钟 `time(nil)`。排查"清零没触发"先问用户当时在不在机器前。
- **改 CrashGuard 前必读 async-signal-safe 纪律**:handler 内禁一切 String/Array/Foundation 构造(malloc 重入死锁;数字格式化手写标量);缓冲 install() 时预分配;**handler 读的每个 static(含默认参数每调用点求值的策略常量与 `Atomic<UInt>` 线程槽)必须在 `signal()` 注册前显式触碰**——Swift static 懒初始化自己要拿锁分配;C 函数指针只能由**顶层函数引用**形成(Swift 6 拒绝静态方法引用和捕上下文闭包,文件尾有 trampoline);`ftruncate`/`sscanf`/`localtime` 都不安全(状态文件定长记录、手写解析、只记 epoch 秒)。**多线程并发撞信号**:用 `Atomic<UInt>` 区分同线程重入(立刻终结防死锁)与他线程并发(`nanosleep` + `time(nil)` 有界等待首发完成审计与 `posix_spawn`,绝不立刻 `SIG_DFL+raise` 截杀——2026-12-03 三线程并发 SIGTRAP 导致未重启实案)。
- **设置窗口用普通 `Window` scene,不是 `Settings` scene**:`Settings` 强制 preference 风工具栏(侧栏钮挤到标题下第二行)+ 不可调宽,且**每次工具栏变动都重新强加**(侧栏折叠动画每帧和 SwiftUI 打架;AppKit 补丁只盖住第一次)。scene 级 `.defaultSize(width:height:)` 是尺寸旋钮(内容 root 的 idealW/H 被忽略);saved autosave frame 会覆盖默认——有意。侧栏自带开关用自置 `ToolbarItem(placement: .navigation)` + `.toolbar(removing: .sidebarToggle)`(内置钮在展开动画开头被挤进 » 溢出菜单,AX 帧级实测每次闪)。`.defaultLaunchBehavior(.suppressed)` 而非 `.restorationBehavior(.disabled)`(后者连 frame autosave 一起丢)。**别再手搓窗口 chrome**(三轮可见接缝后整删)。
- 刘海窗口层级固定 `.statusBar + 8`,属性 `fullScreenAuxiliary` + `stationary` + `canJoinAllSpaces`。
- Swift 6 分布式通知/回调进 MainActor:`Notification` 不是 Sendable,先取值再 hop(见锁屏节)。**`@MainActor` 方法里构造的 `DispatchWorkItem` 闭包会隐式继承 `@MainActor` 隔离**——交给全局队列执行会在入口撞 `_dispatch_assert_queue_fail` SIGTRAP(`HookServer.armRequestDeadline` 2026-12-03 实案),排程必须用主队列。

### 媒体

- **macOS 15.4 起 MediaRemote 私有控制函数锁给 Apple 签名进程,进程内调用静默 no-op**。一切控制(播放/暂停/切歌/seek,含 Music 和 Spotify)走 `MediaRemoteCommander` → mediaremote-adapter perl 桥(spawn `/usr/bin/perl` dlopen framework);读取(标题/艺人/封面/进度/isPlaying)走 `NowPlayingCLI` 守护。**没有 ScriptingBridge/Automation 路线了**,别复活它。
- 调"信息丢失":查 NowPlayingCLI 守护状态 / dylib 解包(`~/Library/Application Support/NemoNotch/MediaRemoteMini.dylib`)/ perl 脚本,别去改 MediaRemote.swift(它只管注册系统通知触发刷新)。
- **perl 守护 dylib 泄漏(2026-11-05 实案,修复三层)**:daemon 模式下每发调用累积内存(闲时 ~7.6KB/发、放歌带 artwork 时 MB 级/发,app 实测 20.5h 涨到 8.8GB 内核 footprint)——垫片在**无 runloop 的常驻进程里 autorelease 池无人排空**;上游 ungive/mediaremote-adapter #20 的"用 ARC 修泄漏"只救一次性 CLI 形态(daemon 常驻是我们自己加的,上游 pl 是一次性的)。修复:① 资产打 `@autoreleasepool` 补丁——源码 vendored 在 `scripts/mediaremote-mini-src/`,`scripts/build-mediaremote-mini.sh` 重编(参数对齐上游 Makefile)替换 `NemoNotch/Resources/MediaRemoteMini.bin.gz`,`scripts/mediaremote-leak-check.sh` 守卫(预热 500 发后量斜率,5000 发断言 <2000B/发,放歌/空闲态皆可);② `DylibExtractionPolicy` 资产指纹强制重解压(sidecar `.sha256` 对不上就重 gunzip——**没有它,老用户升级后 `~/Library` 里的旧 dylib 永不更新**);③ `DaemonMemoryPolicy` 看门狗(proc_pid_rusage **显式 RUSAGE_INFO_V3 flavor**——`rusage_info_current` 会 SIGABRT,PerfProbe 实案;每轮响应查一次,≥256MB 走 restartDaemon)。改垫片行为 = 改 `scripts/mediaremote-mini-src/` 再跑 build + leak-check 两个脚本,别手编二进制。
- **isPlaying 乐观更新 + guard 自愈**:点播放先设乐观值,CLI 轮询不同意时 guard 保护乐观值,一致(或 3s 硬过期)后 CLI 赢;播放器自己的分布式通知也触发刷新加速收敛。按钮永不滞后/闪烁/卡死。
- **seek 一律绝对定位**:`seek(toAbsolute:)` → `MRMediaRemoteSetElapsedTime`,Spotify 也认(它拒的是相对 SkipBackward/Forward 命令,不是绝对定位)。`supportsSeeking` 就是 `duration > 0`,没有按播放器的能力门。
- 封面主色(`ArtworkColor`)在主线程外算,只在封面字节变化时重算。
- **CoreAudio `kAudioHardwarePropertyDefaultOutputDevice` 监听生命周期内只注册一次并保存注销闭包**(`@convention(block)` 固定 block 指针以匹配 `AudioObjectRemovePropertyListenerBlock`):每次设备重绑都重复注册会让系统监听器按 2^N 翻倍,连续运行数日后一次切设备即可堵死主队列并刷爆全部 7MB 日志(`HUDService` 2026-12-03 实案)。

### 蓝牙 / IOKit(实测坑密度最高的区)

- **启动路径绝不能同步碰 IOBluetooth**:`IOBluetoothDevice.register(forConnectNotifications:)` 与 `pairedDevices()` 会同步初始化 CoreBluetooth 协调器,bluetoothd 状态不佳时在信号量上**无限等待**——主线程同步跑 = 整个 app 卡死在 `applicationDidFinishLaunching`(刘海不出现、HookServer 饿死、零报错日志,表象"app 打不开")。注册+枚举挪到带常驻 runloop 的专用线程,只回传 Sendable 地址串,主线程 `IOBluetoothDevice(addressString:)` 重查再挂监听(非 Sendable 设备对象不许跨线程带)。
- **`@objc` 回调必须 `nonisolated` + 拆 Sendable 字段 + `Task { @MainActor }` hop**:IOBluetooth 的回调可能从 CoreBluetooth 协调队列(`com.apple.bluetooth.iobluetooth.coordinatorQueue`)交付(macOS 27 实测,BLE 可重连设备如 AirPods 的连接事件),`@MainActor` 隔离的 `@objc` → `dispatch_assert_queue` 断言 → SIGTRAP("app 打不开"的另一种表象)。回调线程上只调框架 getter 取 name/address/classOfDevice(线程安全),设备对象回主线程重解析。
- **没 `NSBluetoothAlwaysUsageDescription` 碰 IOBluetooth 直接崩**("attempted to access privacy-sensitive data without a usage description");key 以 `INFOPLIST_KEY_NSBluetoothAlwaysUsageDescription` 进 pbxproj(双配置)。有 key 后首次触碰弹进程级蓝牙 TCC,**会挂死单测宿主**(测试 runner 还没连上)→ `UITestMode.isTestHost` 下 `build()` 整个跳过 `bluetooth.bind()`。
- **惰性启动**:`bluetoothToastEnabled`(默认关)是**唯一**启动源——设置里的开关就是用户触发的那一瞬,TCC 弹窗只出现在用户动作处。被拒后用静默 `CBCentralManager.authorization` 读(类属性,不初始化协调器、不弹)渲染提示,绝无自动重试。
- 音频分类纯函数 `BluetoothAudioClassifier`:**只认 major device class == 0x04**。0x100 音频服务位连笔记本/手机都广播(它们有扬声器和麦),会误分类配对的 Mac/iPhone;键盘鼠标是 0x05 且每次睡眠唤醒都重连,绝不能匹配。
- **充电胶囊边缘检测用 Power Source State == "AC Power"**(`kIOPSPowerSourceStateKey`),**不是** `kIOPSIsChargingKey`——满电插着电源时 macOS 不再报 charging,用它会在 100% 时闪一个假"已断开"。没有公开的 external-connected bool(`kIOPSExternalConnectedKey` 私有,SDK 头里没有,别再找)。IOPS 读数不过 TCC。首次读数只种基线(启动时已插着不是新闻;顺带修了每次冷启动弹一次电池药丸的老 bug)。**只跟踪内置电池**(`kIOPSTypeKey == InternalBattery`):IOPS 还会列出 UPS 且顺序不定,多源共用一份基线会把源间差异读成假插拔;台式机无内置电池即不跟踪。判定在纯 `PowerSourceEdge`(已单测),`readBattery()` 只管 IOKit 读取。

### Keychain / 权限 / TCC

- **GUI app 的 `kSecReturnData` 读永远弹跨 app ACL 对话**(no-UI 标志压不住,只有 attributes 读是静默的)→ 凡 Keychain 凭据:**绝不自动弹窗**。存在性探测用 attributes-only(`kSecReturnAttributes`);要授权就渲染 Authorize 按钮(PermissionCard"绝不自动请求"同款);`authorize` 做唯一一次交互读(主线程外),**授权按当前代码 cdhash 记**(`SecCodeCopySigningInformation`,存 UserDefaults);下次启动只在 cdhash 仍匹配时做静默门控读。门控读包 `SecKeychainSetUserInteractionAllowed(false)`(dlsym 解析,`Boolean`→`DarwinBoolean`)——cdhash 过了但 ACL 没持久信任("允许一次"而非"始终允许")时,读**以 `errSecInteractionNotAllowed` 失败而不是弹窗**;没有这层,5 分钟自动刷新定时器会在无人点击时把弹窗顶出来。**忘授权只由 `errSecItemNotFound` 触发**(条目真没了)——瞬时的 `InteractionNotAllowed`(ad-hoc 的 ACL 信任跨睡眠失效)**保留**授权,下次刷新重试静默读。自签部署(2026-10-20 起)让 ACL 跨冷校验保持,残余最坏 = 每次重建后按钮重现一次、点击无对话框即过。
- 权限弹窗只在用户动作那一刻出现(用户明示原则):日历/定位/通知一律 PermissionCard + Grant 按钮,不自动请求;AX 只给系统设置链接(无程序化请求 API);被拒用静默探测渲染提示,绝不自动重试。
- **拖拽授权引导**(列表式隐私面板,`PermissionFlow/`):跟随系统设置窗口用 `CGWindowListCopyWindowInfo`,**不是 AX**——用 AX 读别 app 窗口 frame 自己就需要正在申请的可访问性授权(死锁);窗口服务查询不过 TCC。按 **PID**(从 bundle id `com.apple.systempreferences` 解析)匹配,**绝不用 `kCGWindowOwnerName`**(本地化——中文系统是"系统设置")。CG→AppKit y 翻转:`mainScreenHeight - cgY - cgHeight`。**成功检测只存在于有静默预检的能力**:`AXIsProcessTrusted()`(裸调,不带 Options+prompt)和 `CGPreflightScreenCaptureAccess()`;其余 pane 挂到设置窗关/ESC/3 分钟超时。只有 8 个**有列表可拖**的 pane 显示引导(Accessibility/Full Disk Access/Input Monitoring/Screen Recording/App Management/Developer Tools/Bluetooth/Media & Apple Music);prompt-on-first-use 的能力(摄像头/麦克风/日历…)没有列表,不许显示引导。细节 `docs/permission-drag-guide.md`。

### Hook 端口与发送脚本

- **只有用户的真实 app 写共享 hook 配置**(UserDefaults `hookServerPort` + `hook-sender.sh`/`hermes-hook-sender.sh`/opencode 插件,纯 `UITestMode.ownsSharedHookConfig`,已单测)。单测宿主与 `--uitest` 实例同 bundle id、同 UserDefaults、同 `~/.NemoNotch/hooks`:单测宿主撞 45831 回落 45832 后曾把端口和三份脚本都改写过去然后退出(ready 回调还顺手重装各 CLI 的 hook 配置),**所有 CLI 的事件发往死端口**;`--uitest` 不起 server,但启动时的脚本刷新同样会写。现在非真实 app **不起 hook server**(`AppDependencies`),启动刷新(`AICLIMonitorService`/`HermesService`)与 ready 分支也各自门禁(2026-10-28 实锤:一天的测试/截图运行反复改坏,zcode/Claude 完成提醒「没了」;跑一次 `test.sh` 即可现场复现)。真实 app 每次 listener ready 都按实际端口核对脚本(版本+端口一致即 no-op),被改坏的脚本下次启动自愈——旧版只在回落时重写,默认端口启动修不回来。排查「事件没到」先看 `grep URL_BASE ~/.NemoNotch/hooks/hook-sender.sh` 与 `lsof -iTCP:45831 -sTCP:LISTEN` 是否一致。
- **监听必须钉在回环**:`NWParameters.acceptLocalOnly` 的语义是「本地**链路**」(同网段),不是「本机」;不设 `requiredLocalEndpoint` 时 listener 绑所有网卡(实测 `IPv6 *:45831`,经局域网 IP 可连、`/health` 可答,应用防火墙对 NemoNotch 放行)。现由 `HookServer.listenerParameters` 设 `requiredLocalEndpoint = 127.0.0.1:<port>`(已单测)且 `NWListener(using:)` 不再另传 `on:` 端口;实测新参数下 lsof 为 `IPv4 127.0.0.1`、局域网 IP 连接被拒、同端口第二个 listener 仍以 EADDRINUSE 失败(回落换端口照常)。`lsof` 看到 `*:` 就是回归。
- **外部 Toast API(2026-11-01,插件化第一步)**:本机任意应用 `POST /v1/toast` 弹外来 toast 卡——同一 `X-NemoNotch-Token` 令牌(错/缺 → 401 不弹卡),校验失败 400 记 `.warn`(外来坏输入是最高发源)。红线:`ExternalCardService` 是外来数据的唯一落点,除字段校验外**零语义翻译**——请求体即完整卡面,keyed 重推缺省即清空。外来卡**不触发**全屏辉光、**不受** `completionFlashEnabled` 门禁,走 `AppSettings.externalToastEnabled`(默认开,设置 → 提醒与动效)。keyed 卡身份键 `ext:<app>::<key>`,`app`/`key` 禁含 `::`(防构造碰撞键);无 key 推送每次独立身份。端口发现文件 `~/.NemoNotch/hook-port`(一行端口号,listener ready 时与 `setHookServerPort` 同处写入、同受 `ownsSharedHookConfig` 门禁,外部应用缺失该文件回落 45831)。wire schema 版本化(`schema:1`),未知字段忽略;改语义必须递增版本。`jumpURL`(2026-11-02,additive 字段,schema 仍 1):点击打开该 URL——校验只认「带 scheme 的绝对 URL 且 scheme≠file、≤2048」,其余原样透传到 `CompletionJump.tabLink`,复用 `AppActivator` 既有规则「URL 能打开就赢、打不开回落 `jumpBundleId` 激活」;不做回调/事件(L3 范畴)。**Herdr mod 四字段(2026-11-12,additive,schema 仍 1)**:`tone`(done/decide/approve/error → `ReminderTone` 四色,经代表性 `ReminderKind` 只改环色,外部卡面不渲染 `kind.verb`;带 tone 也不辉光、不受三色开关管)/ `herdrTerminal`(校验 `[机器/]地址`、首字符非 `-`;点卡由 `HerdrJumper` 以参数数组跑 `Herdr.app/Contents/MacOS/Herdr do agent.focus --terminal`,不过 shell,失败回落 `openApp(dev.herdr.app)`;优先于 `jumpURL`)/ `action:"close"`(必须带 key,按 `ext:<app>::<key>` 走 `replace(key:with:nil)`,屏上与等待堆都撤)/ `expiresAt`(Unix 秒 = `CompletionItem.fixedDeadline` 绝对截止,悬停/refill 不顺延;`"infinity"` = `sticky`,必须带 key)。**`icon` 三写法(2026-11-13,additive,schema 仍 1)**:`sf:`/`ai:<AISource rawValue>`(复用 AI 卡品牌 logo)/`app:<bundle id>`(复用通知卡 `AppIconCache`);不认识即 nil→通用图标,**坏 icon 永不 400**;刻意不收图片(外来不可信字节,无需求)。**满员挤卡按 `shownAt` 选最早到的**,不按 deadline——固定截止不代表到达顺序(按 deadline 会把新来的普通卡挤走,测试抓到)。

### Herdr mod(`integrations/herdr-mod/`,2026-11-12 实测)

- **宿主只能是常驻浮窗**:`place:"none"` 不被引用就不启动;`main` 布局只读(改结构须克隆,用户否决);`mod.json` 的 `place` 停靠在本机**不生效**(运行中放入与重启后都没有,`seen.json` 无记录)。现用 `overlay:{kind:"window",key,keep:true,frame:"none",at:{x:66,y:52}}` + 一次 `do mod.open`,Herdr 记进 `windows.json` 的 `kept.main` 并每次启动重开;坐标是相对窗口左上的**绝对定位**,只有 Spaces 标题行位置恒定(Agents 行随窗高/折叠移动)。切到别的布局时不在。
- **卸载顺序:先 `mod.open`(它是开关=关闭)再删文件夹**;反序会留下 `status.errors: "no mod folder"` 且按 id `overlay.close` 关不掉。安装只在 `status.overlays` 不含它时才 `mod.open`(否则把已开的关掉)。`scripts/install-herdr-mod.sh` 已固化这两条。
- **`done` 只表示「你没看着时跑完」**:正盯着的 pane 跑完直接 working→idle,不产生卡——是设计,不是漏报。done→idle 就是「看过了」信号(撤卡)。
- **卡片标题 = 项目 · worktree(无则分支)**(2026-11-15,`placeLabel`,取自 `panes()` 里该 agent 所在 pane 的 cwd/branch,无 cwd 回落 space 名):它就是外部 toast 的 `app`,**而 `app` 是卡身份 `ext:<app>::<key>` 的一部分**——撤卡必须带同一 `app`。mod 在**排队 show 的那一刻**同步记下标题(`headers`),close 用它(POST 未落地前就排进来的 close 才不会错发成 "Herdr");持久化 `openKeys` 存 地址→标题(旧版的地址数组按 "Herdr" 迁移);同一 agent 换了目录再出卡,先撤旧标题那张。
- 边沿纯函数在 `edges.js`(无 herdr 导入),`sh scripts/test-herdr-mod.sh` 用 node 内置 test runner 跑;`herdr-app check <目录>` 是 mod 的加载门禁。

### 日志

- 用 CocoaLumberjack(`LogService`),`~/.NemoNotch/logs/`。**保留不是配置的 7 天**:`DDFileLogger` 默认还有 **1MB 单文件上限**,`maximumNumberOfLogFiles = 7` 下真正驱动滚动的是大小——正常工作日 3–4 个文件,**有效窗口不到两天**。要审计数周的(盖事件、崩溃重启审计)放独立文件(`KeepAwakeEventLog` 思路)。
- 关键点必须打:服务 init/deinit(.info)、外部交互(.info/.error)、状态变化(.debug 带前后值)、错误路径(.warn/.error)。**轮询循环里记状态迁移,不记每次失败 tick**——照字面执行出过真 bug:已删除的 Dock 红点轮询(`NotificationService`)曾每 2s 打一次 "AX not trusted",长到**占全部日志 96%**,4 小时填满一个 1MB 文件把有用的全挤出保留窗。记 last-logged 状态、变了才发。
- **时间戳是本地时间**:CocoaLumberjack 的 `DDLogFileFormatterDefault` **硬编码 UTC**——不覆盖的话文件日志比挂钟慢 8h,与崩溃报告/ps/Console 对不上(真踩过,误读成"进程几小时前就停了")。`LogService` 已装 `timeZone = .current`。注意日志**文件名**仍是 UTC(来自 `DDLogFileManagerDefault`,不走 logFormatter)。
- category 用模块名(`"MediaService"`、`"HookServer"`)。

### 本地化(String Catalog)

- 全部 UI 字符串在 `NemoNotch/Resources/Localizable.xcstrings`(en + zh-Hans)。**保持 Xcode 自己的目录格式**:`"key" : value`(冒号**两侧**空格)、2 空格缩进、`ensure_ascii=False`、保持插入序(**绝不排序**)、空对象展开多行、无尾换行——Xcode GUI 编辑才零 churn。
- **绝不用裸 `json.dump(indent=2)` 写目录**(`": "` + 可能排序 = 每行都重排)。要走 `scripts/xcstrings.py`(`format` 原地归一 / `check` 非规范即非零);pre-commit 对 staged `*.xcstrings` 自动归一,怎么编辑的都无所谓。
- 目录里已有的 `%@`/`%1$@`/空对象条目是 Xcode 自动提取的占位——留着,不是构建噪音。
- **`String(localized:)` 跟系统 locale,`Text` 跟 `.environment(\.locale)`**——app 内切换语言后,key 解析必须用显式 lproj bundle,不能用默认 bundle。

### 工具与探针

- 按查询类型选工具:纯文本/子串 → `rtk grep`/`rg`;符号与调用关系(谁调 X/改 X 影响啥)→ **ripwire**;语法结构形状(文本表达不了的)→ **ast-grep**。别把一切默认交给 Grep/Read。
- **ast-grep 零匹配 ≠ 代码不存在**(pattern 只匹配完整 AST 节点,形状不对就空;先 `--debug-query=pattern` 看解析结果再修规则);关系规则(inside/has)必须带 `stopBy: end`;shell 内联规则元变量写 `\$VAR` 防展开;复杂规则先经 Skill 工具加载 `ast-grep` 技能。
- **ripwire** 只答结构问题(定义/调用/影响面),不答构建/链接/运行时错误。冷启动或压缩后 `ripwire NemoNotch` 重建;`--for="<任务>"` 找该先读的代码;`--expand=SYM` 看单函数别 Read 整文件;写新函数前 `--exemplar` 找同类范例、`--for` 先查现成实现;收尾 `--quality-delta` → `--edit-check` → `--affected`;不确定命令用 `--help-task`。
- **PerfProbe**(`NEMONOTCH_PERF=1` 开):用 `getrusage`,**不是 `proc_pid_rusage`**——当前 SDK 的 `rusage_info_current` 结构版本与内核写回的不一致,调用直接 SIGABRT(实测)。`pthread_main_thread_np`/`THREAD_BASIC_INFO_COUNT`/`TH_USAGE_SCALE`/`TH_FLAGS_IDLE` 是 C 宏,Swift 看不见——主线程 mach port 在 `start()` 里 `pthread_mach_thread_np(pthread_self())` 捕,其余硬编码。

## 对用户的汇报与交互(个人偏好)

- **汇报改动先写背景**(方案/完工汇报/PR 描述的第一段):改之前用户看到 __ / 改之后看到 __;摊方案时再加——做错了用户会看到 __ / 我拿不准的是 __。先于任何 design、字段、实现细节。
- **落地验证指引**:完工给一句「起 app 点哪里能看到它」;纯后台改动写怎么触发、在哪看出来。
- **主语是"用户身上发生什么"**,不用模块名/类名/文件名当主语;**一次只问一个要拍板的问题**。
- **已给规则就照做**,不再展开成新选项。
- **新需求进来**:先给需求文档和原型在哪,等用户读完自己写清单,再对差异。
- 问「最近合了什么」:随机挑 2 个 diff 给看,不列清单。

## 开发约定

- **证据纪律(五级梯子)**:验证声明必须自报梯级——(1) 自述( worthless);(2) 指到 `file:line`;(3) 走失败路径证不可达;(4) **真跑过**(碰真代码的脚本/测试,错时响亮失败);(5) 在运行中的 app 复现。停在 2–3 级可以,**把安全结论当已定而没到 4 级不行**——"听起来对"的行文不管真假都有说服力,自洽不是证据。对真工件验证(跑功能/读真值/看 diff),不用代理(mtime/缓存截图/自述);**验证失败先怀疑观测方法再怀疑系统**;委派工作(subagent/脚本/别的会话)查输出工件,不查 delegate 的总结。`scripts/lint.sh`/`scripts/test.sh` 就是为此存在——可重跑的确定性脚本胜过一次性目测。**披露证据完备度**(octok 借鉴,2026-10-27):梯级说的是"验证有多硬",还有正交一维是"输入有多全"——关键证据未取得时(日志没抓到/截图缺失/复现失败)明说「以下判断只基于 X」,读者有权知道判断吃的是哪种输入。
- 行为基线:假设要说出口;多解释并列出而非默默选一个;最小改动(不顺手"改进"邻近代码/格式;只清自己制造的垃圾);每行改动可追溯到请求;任务转成可验证目标再循环。
- **推翻旧口径 ⇒ 全仓 grep 旧口径残留**(AGENTS.md、docs/、代码注释、测试注释):doc-audit 只管成对断言的机器事实,散文口径的清场靠这一步。
- **原则(触发式,命中即应用;格式:何时触发 → 判据)**:
  - **教训优先结构化**:任何"下次别再犯"——能做成 lint/钩子/脚本强制的就不写提示词,先落门禁;文档是次选(doc-audit 即此哲学的产物)。
  - **观测不成律**:想下「X 导致 Y」的因果结论并写进文档/记忆前——先原样重做确认可复现,验因果一次只动一个变量;做不到就只记现象(失败次数+日志)不写归因。错误归因比没有归因贵:它派你去修错的东西,真因在别处躺着(build.sh 偶发失败的单样本归因是反例)。
  - **命令是目标状态不是单步**:重跑同一命令应从任何中间状态走到终点——已完成的幂等跳过(git feat 对进行中的 worktree 指路、孤儿分支自动挂回),缺的机械步骤自动补齐(feat-done 撞缺评审记录时自己生成模板);只有必须由用户/他方完成的环节才停下,写清在等什么、重跑同一命令继续(octok-platform 借鉴)。
  - **攻击前提**:两个及以上修法共享同一前提且都失败过 → 前提本身错,先质疑前提再写第三个修法("hook 协议不可行"误判的教训:先查兄弟项目实装再下断言)。
  - **先删后加**:排期一次新增/重构,先删死代码/冗余校验/桩引用,在更简的底上动工。
  - **序列可验证单元**:多步工作拆成每个收尾都处于可验证状态的单元,逐个验证再进下一个;提交顺序让评审能顺着序列自证。
  - **造杠杆**:非平凡工作优先造可重跑的工具/脚本(codemod/验证脚本)——手工一遍等于评审无法复跑(scripts/*.sh 即此哲学)。
  - **穷尽设计空间**:无先例的交互/架构决策,先做 2–3 个竞争原型对比再定,不锁死第一版形状(脑暴阶段用)。
- **提问分类器**:要问用户前先自问——答案是否"跑一下就能观察到"(行为/耗时/布局/输出)?能 → 做探针/原型让结果说话,不问;只有真正的产品/偏好取舍留给人。
- **任务入口分流(三入口,硬路由;2026-11-02 起主对话执行,ZCode 与 Claude Code 同一流程)**:执行者永远是主对话——干活的人就是跟用户说话的人;唯一必需的子代理是评审员,其余子代理只在「并行独立探针 / 长输出不想进主对话 / 没见过代码的评审 / 需要更少工具」四种情形按需派(各工具用自己的子代理工具;Claude Code 经 `.claude/skills → ../.zcode/skills` 链接看到同一套技能;手册与脚本不写任一工具的工具名)。
  - **新需求**:brainstorming 脑暴(`.zcode/skills/brainstorming/`,主对话与用户对聊;竞品调研等跑腿可派子代理)→ spec 落 `docs/superpowers/specs/` → writing-plans 写 plan → **用户批准 plan(=写代码前的技术方案停顿)** → executing-plans 主对话逐任务实现(本仓恒选;`subagent-driven-development` 不用)→ 门禁 → 评审 → feat-done。跳过脑暴直接写 plan 是流程违规。
  - **bug**:主对话先复现(证据逐条标梯级)→ 根因不明走 systematic-debugging(≥2 个独立假设且证据不在手才派并行探针,只读回结论)→ **写代码前停顿**:一段话给用户「根因 file:line+梯级 / 修法 / 影响面 / 刻意不做」,等用户一句再动手;未复现的根因首句写「系推断」,未经确认不进修复 → 失败测试先红 → 修复 → `sh scripts/mutate.sh` 验证守卫有牙 → 门禁 → 评审 → feat-done。自检四条(复现确凿/证据链成立/修法机械/有确认探针)不满足就回去挖,不到提议那一步;旧「免闸直通五条件」已作废——停顿无条件,要问的人就是用户。
  - **investigation**(只读调查):引用证据直接作答,不建 worktree 不跑执行环。
  - **门禁与评审(两条路径共用)**:门禁脚本全绿才派评审——`sh scripts/test.sh`(全量,写锚点)/ `sh scripts/lint.sh` / `sh scripts/doc-audit.sh` / `sh scripts/check-arch.sh` / `sh scripts/plan-audit.sh`(有 plan 时),主对话后台跑,不另派「验证工兵」。评审派发 = `sh scripts/review.sh <name>` 生成模板 + `sh scripts/review.sh <name> --prompt` 的输出粘给子代理工具(铁律与 bug 专项镜头在模板里,不手搓);评审员把记录全文返回,主对话**原样**落盘 `.reviews/<name>.md` 单独提交(禁编辑评审文本)。回流:P1/P2 主对话修 → 重跑门禁 → `--prompt --prev <上轮 Reviewed-Head>` 增量复审,≤3 轮;P3 默认不修(≤3 行机械项可顺手);方案被迫变更就回停顿。挑战者第二席默认不开,触及高爆炸半径面(HookServer 协议/钩子脚本/签名部署/持久化格式)时在停顿那一拍提议加开。收尾:主检出 feat-done(合并即自动 `push origin develop`,不再等开口),汇报先背景(改前/改后用户看到什么)+「点哪里能看到」+ 一行度量(token/时长/停顿次数/评审轮数)。
- **生成技能文本不覆盖本仓门禁**:superpowers 等第三方技能是通用产物,自带流程口径(严格 TDD、worktree 内合并收尾等)。技能管"做事的手艺",门禁与已定决策归本手册,冲突时手册赢。恒例:技能的 TDD 要求不推翻「新功能不强制 TDD」;收尾一律 feat-done 主检出合并,不按技能在 worktree 内合并;技能升级换文本不改变这两条。
- **收尾例行(reflect)**:任务合并部署后提炼本次教训——**先读评审记录 Findings 尾部的「教训候选」小节**(评审员在门上的现场观察,比事后回忆新鲜;AI-DLC 学习回路借鉴)→ 再过"能不能做成门禁"检查,能强制的记入 `docs/guardrail-backlog.md` 排期硬化(pstack Backlog 路由同款),其余写进本手册坑总目录或 `docs/experience-playbook.md`。一次性的事不是教训。
- 功能增改后同步更新 `README.md`、`README_CN.md`、`AGENTS.md`(功能描述/技术栈/架构)。
- 设计文档:spec 在 `docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md`,plan 在 `docs/superpowers/plans/`,ship 后 plan 挪 `archive/`;plan 文档随代码一起提交。
- 多 provider 场景协议优先:协议只放公共接口;各 provider 保留自己的 Result 类型与解析逻辑,**别强推统一数据结构**;加 provider 只实现协议,零改既有代码。
- 动手前先查参考项目有没有现成实现(见下)。

## 参考项目与外部手册

- 兄弟目录(本机 `/Users/aa00930/Documents/Learn/macos/`):**evlat**(边栏交互/审批代答/tab 级跳转的参照)、**ping-island**(notch 内审批渲染)、NotchDrop / DynamicNotchKit / Peninsula / Loop / Atoll 等(窗口/动画/设置 UI 参照)。路径随机器变,以 `ls ../` 为准。
- **macOS cookbook 在独立仓库**:`git@github.com:GaoZimeng0425/macos-playbook.git`;本仓库的 `docs/macos` 是指向兄弟检出 `../macos-playbook` 的**本地符号链接且被 gitignore**——fresh clone 里没有,要手动 clone playbook 到兄弟目录才解析。dlopen/MediaRemote/Carbon 热键/AX/IPC/Keychain 等先查 cookbook 再自己推。**更新规则**:任何新增私有 API 调用、系统集成或 `@unchecked Sendable`/`nonisolated(unsafe)` 边界的提交,同一提交里在 cookbook 加对应条目。
- 本仓库经验总结:`docs/experience-playbook.md`(七章 + 可迁移清单);worktree 流程细节:`docs/git-worktree-workflow.md`;拖拽授权:`docs/permission-drag-guide.md`。
