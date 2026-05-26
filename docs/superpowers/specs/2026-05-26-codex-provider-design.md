# Codex Provider 适配设计

**日期**: 2026-05-26
**分支**: `feature/codex-provider`
**范围**: 在现有 `AIProvider` 协议体系下,新增对 OpenAI Codex CLI 的活跃度监听能力(MVP)。

## 1. 背景与目标

NemoNotch 已通过 `ClaudeProvider` / `GeminiProvider` 监听 Claude Code 和 Gemini CLI 两路 AI 会话,数据通道为 **hook 注入 + HTTP 回传 + JSONL 增量解析**。Codex CLI 自 2026 起稳定支持等价的 hook 机制,且 payload 字段名与 Claude 完全一致(`session_id` / `hook_event_name` / `tool_name` / `tool_use_id` / `cwd` / `model`),具备低成本接入条件。

本设计的目标是 **以最小改动新增一个 `CodexProvider`,让 NemoNotch 能感知 Codex 会话的活跃状态**,不引入新抽象、不破坏既有 provider 实现。

### 1.1 v1 范围(显式)

**包含**:
- Hook 安装/卸载(写 `~/.codex/hooks.json`)
- 接收并解析 5 类 hook 事件:`SessionStart` / `UserPromptSubmit` / `PreToolUse` / `PostToolUse` / `Stop`
- 在 `AIChatTab` 显示 Codex 会话卡(idle / working / waiting 状态、当前工具、最近一条消息、cwd、model)
- 设置页 Codex 开关 + Install/Uninstall 按钮
- "已安装待信任"中间态 + 收到首事件自动转活
- `CodexIcon` 资产(light/dark SVG)
- Badge 优先级体系按 `codexEnabled` 过滤

**不包含**:
- JSONL/session 文件解析、token 统计、context 进度条
- PreToolUse 拦截 / Allow-Deny approval 流(`respondToPermission` 为 no-op)
- Subagent 监控(`SubagentStart` / `SubagentStop` 事件忽略)
- `PreCompact` / `PostCompact` 事件
- Codex CLI 安装状态检测(假设用户自行安装)

## 2. 架构选择

### 2.1 已评估的候选

- **A. 平行 Provider 克隆**(选定):`CodexProvider: AIProvider` 是 `ClaudeProvider` 的兄弟,`HookInstaller` 加 `.codex` HookTarget。完全沿用既有 Protocol-First 接缝,改动量小、零抽象、零回归。
- **B. 抽象通用 `HookBasedProvider`**:把三 provider 参数化合并。否决——过早抽象,违反 `CLAUDE.md` "protocol + 独立 Result 类型,不强求统一数据结构" 原则。
- **C. 复用 `ClaudeProvider` 同源处理**:因 payload 字段名一致看似可行,但 source 枚举、模型名格式、`isHookInstalled` 状态都需要分开,塞一起会变成 if-else 地狱。否决。

### 2.2 选定方案 A 的理由

- 项目架构 roadmap (`docs/superpowers/plans/archive/2026-05-11-architecture-roadmap.md`) 明确把 Codex 列为新 provider 接入目标,接缝早已预留
- `HookEvent` 结构体已经有 `cliSource` 鉴别字段,路由层只需加一个 case
- Codex 与 Claude 的 hook payload 是同构 JSON,无需新建 payload 适配层
- 风险仅集中在新文件,既有 `ClaudeProvider` / `GeminiProvider` 不受影响

## 3. 详细设计

### 3.1 数据模型层 (`Models/`)

**`AIProvider.swift`**:

- `AISource` 枚举增加 `case codex`
- `AISessionState.displayModel` 的 switch 增加 `case .codex: return formatCodexModel(model)`
- 新增 private static `formatCodexModel(_ model: String) -> String`:MVP 直接返回原 model 字符串(如 `gpt-5-codex`),不做品牌前缀剥离

**`HookEvent.swift`**: 无需修改 —— `cliSource` 字段已存在,sender 脚本注入 `"cli_source": "codex"` 即可。

### 3.2 Hook 安装层 (`Services/HookInstaller.swift`)

**`HookTarget` 枚举增加 `.codex` case**,对应:

| 字段 | 值 |
|---|---|
| `settingsPath` | `~/.codex/hooks.json` |
| `hookEvents` | `["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop"]` |
| `cliSourceTag` | `"codex"`(注入 sender 脚本) |

**写入文件 schema**(Codex 文档约定):

```json
{
  "hooks": {
    "SessionStart": [
      { "matcher": "", "hooks": [{ "type": "command", "command": "<sender.sh path>" }] }
    ],
    "UserPromptSubmit": [...],
    "PreToolUse": [...],
    "PostToolUse": [...],
    "Stop": [...]
  }
}
```

与 Claude `settings.json` 是同构 schema,但 Codex `hooks.json` 通常仅含 `hooks` 顶级键。

**`install` / `uninstall` / `isInstalled` 函数体调整**:现行实现读取整个 settings 字典并保留无关键,Codex 文件天然只含 `hooks` —— 同样的代码路径对三方都成立,无需分支。

**Sender 脚本设计**:沿用 `HermesHookInstaller` 模式,而非与 Claude/Gemini 共用 `hook-sender.sh`。

- 新文件 `~/.NemoNotch/hooks/codex-hook-sender.sh`,由 `HookInstaller.ensureScriptExists()` 的 codex 分支生成
- 脚本内 python3 一步显式注入 `"cli_source": "codex"` 到 stdin JSON 后再 POST 到 `127.0.0.1:<port>/hook`,与 Hermes 脚本对称
- 写入 `~/.codex/hooks.json` 的 hook command 路径指向此脚本
- 避免依赖 `AICLIMonitorService.routeEvent` 现有的字符串启发式("contains gemini")—— 启发式对 Codex 不可靠

**`HookTarget` 枚举设计**:增加每个 target 自己的 sender 脚本路径与生成模板。现行枚举如只暴露 `settingsPath` / `hookEvents`,需扩展 `senderScriptPath` 与 `senderScriptContent` —— 这是为 Codex 引入的小重构,Claude/Gemini 沿用同一脚本路径不破坏既有行为。

### 3.3 Provider 实现层 (`Services/CodexProvider.swift` 新文件)

约 150 行,完全 mirror `ClaudeProvider` 的接口:

```swift
@MainActor
@Observable
final class CodexProvider: AIProvider {
    let source: AISource = .codex
    var isHookInstalled: Bool

    private let store: AISessionStore
    private weak var hookServer: HookServer?

    init(store: AISessionStore) {
        self.store = store
        self.isHookInstalled = HookInstaller.isInstalled(.codex)
    }

    func setHookServer(_ server: HookServer) { self.hookServer = server }

    func handleEvent(_ event: HookEvent) {
        guard let sessionId = event.sessionId else { return }
        store.mutateOrCreate(sessionId: sessionId, source: .codex) { session in
            session.lastEventTime = Date()
            session.lastEventName = event.hookEventName
            if let cwd = event.cwd { session.cwd = cwd }

            switch event.hookEventName {
            case "SessionStart":
                session.phase = .idle
            case "UserPromptSubmit":
                session.phase = .processing
                if let msg = event.message { session.lastUserMessage = String(msg.prefix(80)) }
            case "PreToolUse":
                session.phase = .processing
                session.currentTool = event.toolName
                session.isPreToolUse = true
            case "PostToolUse":
                session.phase = .processing
                session.isPreToolUse = false
            case "Stop":
                session.phase = .idle
                session.currentTool = nil
            default: break
            }
        }
    }

    func installHooks() {
        do {
            try HookInstaller.install(.codex)
            isHookInstalled = HookInstaller.isInstalled(.codex)
        } catch {
            LogService.error("Codex hook install failed: \(error)", category: "CodexProvider")
        }
    }

    func uninstallHooks() {
        try? HookInstaller.uninstall(.codex)
        isHookInstalled = false
    }

    func respondToPermission(sessionId: String, approved: Bool) {
        // MVP no-op — Codex permission approval 流暂不接入
    }
}
```

**事件 → SessionPhase 映射**:

| HookEvent | phase | 副作用 |
|---|---|---|
| SessionStart | `.idle` | 创建 session,记 cwd |
| UserPromptSubmit | `.processing` | `lastUserMessage` 截前 80 字 |
| PreToolUse | `.processing` | `currentTool = toolName`, `isPreToolUse = true` |
| PostToolUse | `.processing` | `isPreToolUse = false` |
| Stop | `.waitingForInput` | 清空 `currentTool` —— 与 ClaudeProvider 一致(Stop 语义是"agent 暂停,等待下一条用户输入") |

### 3.4 路由层 (`Services/AICLIMonitorService.swift`)

**改动点**(均为追加,不替换):

1. `init`:增加 `let codex = CodexProvider(store: store)` + `codex.setHookServer(hookServer)`
2. 新属性:`let codexProvider: CodexProvider`
3. `routeEvent` switch 增加 `case "codex": codexProvider.handleEvent(event)`
4. `anyHookInstalled` 计算属性 OR 上 `codexProvider.isHookInstalled`
5. `installHooks()` 增加 `codexProvider.installHooks()`(在 `appSettings.codexEnabled` 为 true 时)
6. `respondToPermission` switch 增加 `case .codex: codexProvider.respondToPermission(...)`
7. `handleServerReady` 调用 `try? HookInstaller.install(.codex)`(仅当用户已开启 codexEnabled)

### 3.5 设置层 (`Models/AppSettings.swift` + `Settings/SettingsView.swift`)

**`AppSettings`**:
- 新增 `var codexEnabled: Bool`,默认 `false`,UserDefaults key `"ai.codexEnabled"`
- 与现有 `claudeEnabled` / `geminiEnabled` 同样的 `@Observable` 持久化模式

**`SettingsView`** AI Providers 段增加一行:
- Toggle: "Enable Codex monitoring"
- Install/Uninstall 按钮(根据 `codexProvider.isHookInstalled`)
- 信任提示标签:`isHookInstalled && noCodexSessionsYet` 时显示

### 3.6 Trust UX 子状态

Codex hook 安装后必须用户在 Codex CLI 输入 `/hooks` 信任,否则零事件。设计提示流程:

**状态判定**(派生,非新字段):
```swift
enum CodexTrustState {
    case notInstalled        // !isHookInstalled
    case pendingTrust        // isHookInstalled && !store.sessions.contains { $0.source == .codex }
    case active              // isHookInstalled && store.sessions.contains { $0.source == .codex }
}
```

**UI 表现**:
- `notInstalled` → "Install Codex hooks" 按钮
- `pendingTrust` → 黄色提示卡: "Hook 已安装,请在 Codex CLI 输入 `/hooks` 信任" + 一键复制命令按钮
- `active` → 正常会话卡渲染

收到首个 `SessionStart` / `UserPromptSubmit` 事件后,`store.sessions` 自动新增 Codex session,`pendingTrust` 自动转 `active`,无需额外信号。

### 3.7 UI 整合

**资产**:
- 创建 `NemoNotch/Assets.xcassets/CodexIcon.imageset/`
- `Contents.json` 配 Any Appearance + Dark Appearance 两个 variant
- 复制 `/Users/gaozimeng/Downloads/Codex_light_dark/Codex_light.svg` 和 `Codex_dark.svg`(注:此源文件不在仓库,实施时由开发者本地拷贝)

**`AIChatTab.swift`**:
- `providerCard(source:)` 系列函数已按 `AISource` switch,添加 `.codex` 分支
- `sourceIcon(_:size:)` 增加 `case .codex: Image("CodexIcon").resizable()...`
- `headerMeterSessions` / `allSessions` 计算属性按 `appSettings.codexEnabled` 过滤(参照 Claude/Gemini 当前做法)

**Badge 优先级**(`CompactBadge`):
- 现行链 `ai approval > notification > pomodoro > agents > ai working > media > calendar`
- Codex 走 "ai working" 节点,跟 Claude/Gemini 同优先级
- `claudeEnabled || geminiEnabled || codexEnabled` 任一为 true 且有活跃 session 时触发

### 3.8 i18n (`Localizable.xcstrings`)

新增 key:

| Key | 中 | 英 |
|---|---|---|
| `ai.codex` | Codex | Codex |
| `ai.codex.install` | 安装 Codex hooks | Install Codex hooks |
| `ai.codex.uninstall` | 卸载 Codex hooks | Uninstall Codex hooks |
| `ai.codex.pending_trust` | Hook 已安装,请在 Codex CLI 输入 `/hooks` 信任 | Hooks installed — open Codex CLI and run `/hooks` to trust |
| `ai.codex.copy_trust_cmd` | 复制 `/hooks` 命令 | Copy `/hooks` command |

### 3.9 错误与边界

- `~/.codex/` 目录不存在:`HookInstaller.install(.codex)` 在写入前 `FileManager.default.createDirectory(withIntermediateDirectories: true)`(现有 Claude 实现已有该逻辑,泛化即可)
- `hooks.json` 损坏或非法 JSON:`install` 已经 `try? JSONSerialization.jsonObject`,失败时从空字典起步覆写(与 Claude 行为一致)
- Codex CLI 未安装:NemoNotch 不主动检测,只确保写入文件不会失败;用户首次启动 Codex 时 hook 自动激活
- 用户在 Codex CLI 中 `/hooks` 拒绝信任:NemoNotch 持续显示 pendingTrust;无超时降级(MVP 不引入额外状态机)

## 4. 测试

**新增** `NemoNotchTests/CodexProviderTests.swift`(Swift Testing):
- `testSessionStartCreatesIdleSession`
- `testUserPromptSubmitMovesToProcessing`
- `testPreToolUseRecordsToolName`
- `testPostToolUseClearsPreFlag`
- `testStopReturnsToIdle`
- `testLastUserMessageIsTruncatedTo80`

**新增** `HookInstallerTests` 中 `testCodexInstallWritesExpectedJSON`(若 `HookInstallerTests` 不存在则新建):
- 用临时目录覆盖 `settingsPath`,断言写出文件解析后含 5 个事件键且每个事件下 `command` 指向 sender 脚本

**不测试**:
- 实际 Codex CLI 启动与 hook 触发(依赖外部工具)
- `~/.codex/` 真实文件系统(MVP 通过依赖注入或临时目录)

## 5. 文档与 release notes

- `README.md` / `README_CN.md`:AI Providers 段加 Codex 行
- `CLAUDE.md`:
  - AI Service Architecture mermaid 图增加 `CodexProvider` 节点
  - 不开新章节,沿用现有结构
- 不写 macos-cookbook 条目(本变更未涉及新私有 API / 系统集成)

## 6. 实施顺序建议

后续 writing-plans 阶段会展开成可逐步验证的步骤,大致顺序:

1. 数据模型(AISource / formatCodexModel) — 编译应不破坏
2. CodexIcon 资产
3. HookInstaller `.codex` HookTarget + sender 脚本模板
4. CodexProvider 实现 + 单元测试
5. AICLIMonitorService 路由接入
6. AppSettings `codexEnabled` + SettingsView 入口
7. AIChatTab 卡渲染 + pendingTrust 中间态
8. Badge / i18n / 文档收尾

每步可单独跑测试 + 手动 smoke。

## 7. 范围外提醒(回归用)

完成 v1 后,后续可独立加帽:
- Codex session 文件解析(需先调研 Codex 会话存储位置与格式)
- PermissionRequest 事件接入与 NemoNotch 内 Allow/Deny UI 回写
- SubagentStart/Stop → 现有 `SubagentState` 集成
- `PreCompact` / `PostCompact` token 重置
- Token 统计(可能需要 Codex 在 hook payload 中本身就带 usage 字段,目前未确认)
