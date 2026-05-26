# Codex Provider Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a `CodexProvider: AIProvider` that monitors OpenAI Codex CLI sessions via `~/.codex/hooks.json` and shows session activity in NemoNotch's `AIChatTab` (MVP — activity-only, no JSONL parsing or approval flow).

**Architecture:** Mirror the existing `ClaudeProvider`/`GeminiProvider` Protocol-First seam. Add `.codex` case to `AISource` and `HookTarget`, write a new `CodexProvider.swift` (~150 LOC), extend the existing `hook-sender.sh` to detect Codex CLI by parent process. Route events in `AICLIMonitorService` by `cli_source: "codex"`. UI mirrors Claude/Gemini provider cards, with a new "pending trust" intermediate state derived from `store.sessions(for: .codex).isEmpty`.

**Tech Stack:** Swift 6 + SwiftUI, `@Observable`, `JSONSerialization`, Swift Testing for unit tests, `Localizable.xcstrings` for i18n.

**Spec:** `docs/superpowers/specs/2026-05-26-codex-provider-design.md`

**Branch:** `feature/codex-provider` (already created, design spec committed at 9826822)

---

## Spec refinement (decided after code-spelunking pass)

**Section 3.2 sender script:** The existing `hook-sender.sh` (in `HookInstaller.ensureScriptExists`) already detects the CLI by parent-process pattern matching (`*claude*` / `*gemini*` case statement). Adding a `*codex*` branch is 4 lines and keeps a single sender script in `~/.NemoNotch/hooks/`. **This supersedes spec section 3.2's "separate `codex-hook-sender.sh`" prescription.** Rationale: less divergence, fewer files, and the spec's concern (avoiding `routeEvent`'s gemini-substring heuristic) is solved equally well by the sender's explicit `CLI_SOURCE` injection.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `NemoNotch/Models/AIProvider.swift` | Modify | Add `.codex` to `AISource`; add `formatCodexModel` |
| `NemoNotch/Services/HookInstaller.swift` | Modify | Add `.codex` to `HookTarget` enum; bump script version; extend CLI detection in `ensureScriptExists` |
| `NemoNotch/Services/CodexProvider.swift` | Create | New `CodexProvider: AIProvider` implementation |
| `NemoNotch/Services/AICLIMonitorService.swift` | Modify | Instantiate + wire codex provider into routing |
| `NemoNotch/Models/AppSettings.swift` | Modify | Add `codexEnabled` flag |
| `NemoNotch/Settings/SettingsView.swift` | Modify | Add Codex toggle + Install/Uninstall row |
| `NemoNotch/Tabs/AIChatTab.swift` | Modify | Add Codex card to recoveryCards + filter + counts; show "pending trust" state |
| `NemoNotch/Notch/Badge/BadgeViewModel.swift` | Modify | Add codex case to provider gate |
| `NemoNotch/Assets.xcassets/CodexIcon.imageset/` | Create | Light/dark SVG asset (sourced from `~/Downloads/Codex_light_dark/`) |
| `NemoNotch/Localizable.xcstrings` | Modify | Add 5 codex-related strings (zh/en) |
| `NemoNotchTests/CodexProviderTests.swift` | Create | Phase-transition tests for the 5 supported events |
| `NemoNotchTests/HookInstallerCodexTests.swift` | Create | JSON schema correctness for `.codex` target |
| `README.md`, `README_CN.md`, `CLAUDE.md` | Modify | Update AI provider list + architecture diagram |

---

## Task 1: AISource enum + Codex model formatter

**Files:**
- Modify: `NemoNotch/Models/AIProvider.swift`

- [ ] **Step 1: Add `.codex` to AISource**

Edit `NemoNotch/Models/AIProvider.swift` line 3-6:

```swift
enum AISource: String, Codable, CaseIterable {
    case claude
    case gemini
    case codex
}
```

- [ ] **Step 2: Add Codex branch to `displayModel`**

Edit `NemoNotch/Models/AIProvider.swift` `displayModel` computed property:

```swift
var displayModel: String? {
    guard let model, !model.isEmpty else { return nil }
    switch source {
    case .claude:
        return formatClaudeModel(model)
    case .gemini:
        return formatGeminiModel(model)
    case .codex:
        return formatCodexModel(model)
    }
}
```

- [ ] **Step 3: Add `formatCodexModel` helper**

Add right after `formatGeminiModel` at the bottom of `AISessionState`:

```swift
private func formatCodexModel(_ model: String) -> String {
    var cleaned = model
    if cleaned.hasPrefix("gpt-") { cleaned = String(cleaned.dropFirst(4)) }
    return cleaned
        .split(separator: "-")
        .map { $0.prefix(1).uppercased() + $0.dropFirst() }
        .joined(separator: " ")
}
```

- [ ] **Step 4: Build to verify no compile errors**

Run: `xcodebuild build -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' -quiet 2>&1 | tail -20`
Expected: build succeeds (warnings about missing exhaustive switches in other files where we'll fix later are OK; errors are not).

**Note:** This step likely fails to compile because `AIChatTab.swift:18-22`, `BadgeViewModel.swift:44-45`, etc. switch on `AISource` without a `.codex` case. That's expected — the next tasks add those cases. Skip to step 5 — we'll commit, and the next tasks restore compilation.

- [ ] **Step 5: Commit**

```bash
git add NemoNotch/Models/AIProvider.swift
git commit -m "feat(codex): add .codex AISource and model formatter"
```

---

## Task 2: CodexIcon asset

**Files:**
- Create: `NemoNotch/Assets.xcassets/CodexIcon.imageset/Contents.json`
- Create: `NemoNotch/Assets.xcassets/CodexIcon.imageset/Codex_light.svg`
- Create: `NemoNotch/Assets.xcassets/CodexIcon.imageset/Codex_dark.svg`

- [ ] **Step 1: Create the imageset directory**

```bash
mkdir -p NemoNotch/Assets.xcassets/CodexIcon.imageset
```

- [ ] **Step 2: Copy SVG sources**

```bash
cp ~/Downloads/Codex_light_dark/Codex_light.svg NemoNotch/Assets.xcassets/CodexIcon.imageset/
cp ~/Downloads/Codex_light_dark/Codex_dark.svg NemoNotch/Assets.xcassets/CodexIcon.imageset/
```

- [ ] **Step 3: Write Contents.json**

Write `NemoNotch/Assets.xcassets/CodexIcon.imageset/Contents.json`:

```json
{
  "images" : [
    {
      "appearances" : [
        {
          "appearance" : "luminosity",
          "value" : "light"
        }
      ],
      "filename" : "Codex_light.svg",
      "idiom" : "universal"
    },
    {
      "appearances" : [
        {
          "appearance" : "luminosity",
          "value" : "dark"
        }
      ],
      "filename" : "Codex_dark.svg",
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  },
  "properties" : {
    "preserves-vector-representation" : true
  }
}
```

- [ ] **Step 4: Verify the asset shows up**

Run: `ls NemoNotch/Assets.xcassets/CodexIcon.imageset/`
Expected:
```
Codex_dark.svg
Codex_light.svg
Contents.json
```

(The Xcode 16 file-sync project picks this up automatically — no `project.pbxproj` edit needed per project memory.)

- [ ] **Step 5: Commit**

```bash
git add NemoNotch/Assets.xcassets/CodexIcon.imageset/
git commit -m "feat(codex): add CodexIcon imageset (light/dark SVG)"
```

---

## Task 3: HookTarget.codex + extend sender script

**Files:**
- Modify: `NemoNotch/Services/HookInstaller.swift`

- [ ] **Step 1: Add `.codex` to HookTarget enum**

Edit `NemoNotch/Services/HookInstaller.swift` lines 3-26:

```swift
enum HookTarget {
    case claude
    case gemini
    case codex

    var settingsPath: String {
        switch self {
        case .claude: return NSHomeDirectory() + "/.claude/settings.json"
        case .gemini: return NSHomeDirectory() + "/.gemini/settings.json"
        case .codex: return NSHomeDirectory() + "/.codex/hooks.json"
        }
    }

    var hookEvents: [String] {
        switch self {
        case .claude: return [
                "PreToolUse", "PostToolUse", "Stop", "SessionStart",
                "SessionEnd", "Notification", "UserPromptSubmit", "PermissionRequest",
            ]
        case .gemini: return [
                "SessionStart", "SessionEnd", "Notification",
                "BeforeAgent", "AfterAgent", "BeforeTool", "AfterTool",
            ]
        case .codex: return [
                "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop",
            ]
        }
    }
}
```

- [ ] **Step 2: Bump scriptVersion**

Edit `NemoNotch/Services/HookInstaller.swift` line 35:

```swift
private static let scriptVersion = "# version: 14"
```

- [ ] **Step 3: Extend CLI detection in sender script**

Edit `NemoNotch/Services/HookInstaller.swift` lines 162-182 (inside the script string literal in `ensureScriptExists`). Replace the existing detection block with:

```swift
        # Detect which CLI invoked this hook
        if [ -n "$GEMINI_SESSION_ID" ]; then
            CLI_SOURCE="gemini"
        elif [ -n "$CLAUDE_SESSION_ID" ]; then
            CLI_SOURCE="claude"
        elif [ -n "$CODEX_SESSION_ID" ]; then
            CLI_SOURCE="codex"
        else
            PARENT_PID=$PPID
            COMMAND_LINE=$(ps -o args= -p "$PARENT_PID" 2>/dev/null || echo "")
            if echo "$COMMAND_LINE" | grep -q "gemini"; then
                CLI_SOURCE="gemini"
            elif echo "$COMMAND_LINE" | grep -q "claude"; then
                CLI_SOURCE="claude"
            elif echo "$COMMAND_LINE" | grep -q "codex"; then
                CLI_SOURCE="codex"
            else
                PARENT=$(ps -o comm= -p "$PARENT_PID" 2>/dev/null || echo "")
                case "$PARENT" in
                    *gemini*)  CLI_SOURCE="gemini" ;;
                    *claude*)  CLI_SOURCE="claude" ;;
                    *codex*)   CLI_SOURCE="codex" ;;
                    *)         CLI_SOURCE="unknown" ;;
                esac
            fi
        fi
```

- [ ] **Step 4: Update sender-script header comment**

Edit `NemoNotch/Services/HookInstaller.swift` line 157 (inside the script literal):

```swift
        # hook-sender.sh — forwards Claude Code / Gemini CLI / Codex CLI hook events to NemoNotch over TCP loopback.
```

- [ ] **Step 5: Commit**

```bash
git add NemoNotch/Services/HookInstaller.swift
git commit -m "feat(codex): add .codex HookTarget and extend sender CLI detection"
```

---

## Task 4: HookInstaller Codex test

**Files:**
- Create: `NemoNotchTests/HookInstallerCodexTests.swift`

- [ ] **Step 1: Inspect existing test layout**

Run: `ls NemoNotchTests/`
Confirm: the tests use Swift Testing (`import Testing`, `@Test`).

- [ ] **Step 2: Write the failing test**

Write `NemoNotchTests/HookInstallerCodexTests.swift`:

```swift
import Testing
import Foundation
@testable import NemoNotch

struct HookInstallerCodexTests {
    @Test
    func codexTargetHasCorrectSettingsPath() {
        let path = HookTarget.codex.settingsPath
        #expect(path.hasSuffix("/.codex/hooks.json"))
    }

    @Test
    func codexTargetHasFiveEvents() {
        let events = HookTarget.codex.hookEvents
        #expect(events.count == 5)
        #expect(events.contains("SessionStart"))
        #expect(events.contains("UserPromptSubmit"))
        #expect(events.contains("PreToolUse"))
        #expect(events.contains("PostToolUse"))
        #expect(events.contains("Stop"))
    }

    @Test
    func codexTargetDoesNotIncludeUnsupportedEvents() {
        let events = HookTarget.codex.hookEvents
        #expect(!events.contains("PermissionRequest"))
        #expect(!events.contains("SubagentStart"))
        #expect(!events.contains("PreCompact"))
        #expect(!events.contains("Notification"))
    }
}
```

- [ ] **Step 3: Run the tests**

Run: `xcodebuild test -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' -only-testing:NemoNotchTests/HookInstallerCodexTests 2>&1 | tail -30`
Expected: 3 tests pass.

- [ ] **Step 4: Commit**

```bash
git add NemoNotchTests/HookInstallerCodexTests.swift
git commit -m "test(codex): verify HookTarget.codex paths and events"
```

---

## Task 5: CodexProvider implementation (TDD)

**Files:**
- Create: `NemoNotch/Services/CodexProvider.swift`
- Create: `NemoNotchTests/CodexProviderTests.swift`

- [ ] **Step 1: Write the failing CodexProviderTests**

Write `NemoNotchTests/CodexProviderTests.swift`:

```swift
import Testing
import Foundation
@testable import NemoNotch

@MainActor
struct CodexProviderTests {
    private func makeEvent(
        _ name: String,
        sessionId: String = "test-session",
        toolName: String? = nil,
        toolUseId: String? = nil,
        message: String? = nil,
        cwd: String? = "/tmp/test"
    ) throws -> HookEvent {
        var dict: [String: Any] = [
            "hook_event_name": name,
            "session_id": sessionId,
            "cli_source": "codex",
        ]
        if let toolName { dict["tool_name"] = toolName }
        if let toolUseId { dict["tool_use_id"] = toolUseId }
        if let message { dict["message"] = message }
        if let cwd { dict["cwd"] = cwd }
        let data = try JSONSerialization.data(withJSONObject: dict)
        return try JSONDecoder().decode(HookEvent.self, from: data)
    }

    @Test
    func sessionStartCreatesIdleSession() throws {
        let store = AISessionStore()
        let provider = CodexProvider(store: store)

        provider.handleEvent(try makeEvent("SessionStart"))

        let session = try #require(store.get("test-session"))
        #expect(session.source == .codex)
        #expect(session.phase == .idle)
        #expect(session.cwd == "/tmp/test")
    }

    @Test
    func userPromptSubmitMovesToProcessing() throws {
        let store = AISessionStore()
        let provider = CodexProvider(store: store)

        provider.handleEvent(try makeEvent("SessionStart"))
        provider.handleEvent(try makeEvent("UserPromptSubmit", message: "hello world"))

        let session = try #require(store.get("test-session"))
        if case .processing = session.phase {} else {
            Issue.record("Expected .processing, got \(session.phase)")
        }
        #expect(session.lastUserMessage == "hello world")
    }

    @Test
    func preToolUseRecordsToolName() throws {
        let store = AISessionStore()
        let provider = CodexProvider(store: store)

        provider.handleEvent(try makeEvent("SessionStart"))
        provider.handleEvent(try makeEvent("PreToolUse", toolName: "shell", toolUseId: "t1"))

        let session = try #require(store.get("test-session"))
        #expect(session.currentTool == "shell")
        #expect(session.isPreToolUse == true)
    }

    @Test
    func postToolUseClearsPreFlag() throws {
        let store = AISessionStore()
        let provider = CodexProvider(store: store)

        provider.handleEvent(try makeEvent("SessionStart"))
        provider.handleEvent(try makeEvent("PreToolUse", toolName: "shell", toolUseId: "t1"))
        provider.handleEvent(try makeEvent("PostToolUse", toolName: "shell", toolUseId: "t1"))

        let session = try #require(store.get("test-session"))
        #expect(session.isPreToolUse == false)
        #expect(session.currentTool == nil)
    }

    @Test
    func stopReturnsToIdle() throws {
        let store = AISessionStore()
        let provider = CodexProvider(store: store)

        provider.handleEvent(try makeEvent("SessionStart"))
        provider.handleEvent(try makeEvent("UserPromptSubmit", message: "hi"))
        provider.handleEvent(try makeEvent("Stop"))

        let session = try #require(store.get("test-session"))
        #expect(session.phase == .idle)
        #expect(session.currentTool == nil)
    }

    @Test
    func lastUserMessageIsTruncatedTo80() throws {
        let store = AISessionStore()
        let provider = CodexProvider(store: store)
        let long = String(repeating: "a", count: 200)

        provider.handleEvent(try makeEvent("SessionStart"))
        provider.handleEvent(try makeEvent("UserPromptSubmit", message: long))

        let session = try #require(store.get("test-session"))
        #expect(session.lastUserMessage?.count == 80)
    }

    @Test
    func eventWithoutSessionIdIsIgnored() throws {
        let store = AISessionStore()
        let provider = CodexProvider(store: store)

        // Build a synthetic event with empty session_id
        var dict: [String: Any] = [
            "hook_event_name": "SessionStart",
            "cli_source": "codex",
        ]
        dict["session_id"] = NSNull()
        // JSON encode/decode to get a HookEvent with nil sessionId
        let data = try JSONSerialization.data(withJSONObject: dict)
        let event = try JSONDecoder().decode(HookEvent.self, from: data)

        provider.handleEvent(event)
        #expect(store.sortedSessions.isEmpty)
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `xcodebuild test -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' -only-testing:NemoNotchTests/CodexProviderTests 2>&1 | tail -30`
Expected: compile error — `CodexProvider` doesn't exist yet.

- [ ] **Step 3: Create CodexProvider with minimum implementation**

Write `NemoNotch/Services/CodexProvider.swift`:

```swift
import Foundation

@MainActor
@Observable
final class CodexProvider: AIProvider {
    let source: AISource = .codex
    var isHookInstalled = false

    private let store: AISessionStore
    private weak var hookServer: HookServer?
    private var timeoutTimer: Timer?

    init(store: AISessionStore) {
        self.store = store
        isHookInstalled = HookInstaller.isInstalled(.codex)
    }

    func setHookServer(_ server: HookServer) {
        hookServer = server
    }

    func installHooks() {
        do {
            try HookInstaller.install(.codex)
            isHookInstalled = true
        } catch {
            LogService.error("Failed to install Codex hooks: \(error)", category: "CodexProvider")
        }
    }

    func uninstallHooks() {
        do {
            try HookInstaller.uninstall(.codex)
            isHookInstalled = false
        } catch {
            LogService.error("Failed to uninstall Codex hooks: \(error)", category: "CodexProvider")
        }
    }

    func respondToPermission(sessionId: String, approved: Bool) {
        // MVP no-op — Codex permission approval not supported yet
    }

    // MARK: - Event Handling

    func handleEvent(_ event: HookEvent) {
        guard let sessionId = event.sessionId, !sessionId.isEmpty else { return }
        let now = Date()

        switch event.hookEventName {
        case "SessionStart":
            var session = AISessionState(sessionId: sessionId, source: .codex)
            session.phase = .idle
            applyContext(to: &session, event: event)
            store.upsert(session)

        case "UserPromptSubmit":
            store.mutateOrCreate(sessionId, source: .codex) { session in
                session.phase = session.phase.transition(to: .processing)
                if let msg = event.message, !msg.isEmpty {
                    session.lastUserMessage = String(msg.prefix(80))
                    if session.firstUserMessage == nil {
                        session.firstUserMessage = String(msg.prefix(80))
                    }
                }
                self.applyContext(to: &session, event: event)
                session.lastEventTime = now
            }

        case "PreToolUse":
            store.mutateOrCreate(sessionId, source: .codex) { session in
                session.phase = session.phase.transition(to: .processing)
                session.currentTool = event.toolName
                session.isPreToolUse = true
                self.applyContext(to: &session, event: event)
                session.lastEventTime = now
            }

        case "PostToolUse":
            store.mutateOrCreate(sessionId, source: .codex) { session in
                session.currentTool = nil
                session.isPreToolUse = false
                self.applyContext(to: &session, event: event)
                session.lastEventTime = now
            }

        case "Stop":
            guard store.contains(sessionId) else { return }
            store.mutate(sessionId) { session in
                session.phase = session.phase.transition(to: .idle)
                session.currentTool = nil
                session.isPreToolUse = false
                self.applyContext(to: &session, event: event)
                session.lastEventTime = now
            }

        default:
            break
        }

        scheduleTimeoutCleanup()
    }

    // MARK: - Helpers

    private func applyContext(to session: inout AISessionState, event: HookEvent) {
        if let cwd = event.cwd { session.cwd = cwd }
        if let msg = event.message, !msg.isEmpty { session.lastMessage = msg }
        session.lastEventName = event.hookEventName
    }

    // MARK: - Timeout cleanup

    private static let cleanupTickInterval: TimeInterval = 60
    private static let removeStaleThreshold: TimeInterval = 1800 // 30 min

    private func scheduleTimeoutCleanup() {
        guard timeoutTimer == nil else { return }
        timeoutTimer = Timer.scheduledTimer(
            withTimeInterval: Self.cleanupTickInterval,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.cleanupStaleSessions()
            }
        }
    }

    private func cleanupStaleSessions() {
        let now = Date()
        let removeCutoff = now.addingTimeInterval(-Self.removeStaleThreshold)

        for session in store.sessions(for: .codex) where session.lastEventTime < removeCutoff {
            store.remove(session.id)
            LogService.info(
                "Removed stale Codex session \(session.id.prefix(8))",
                category: "CodexProvider"
            )
        }

        if store.sessions(for: .codex).isEmpty {
            timeoutTimer?.invalidate()
            timeoutTimer = nil
        }
    }
}
```

- [ ] **Step 4: Run tests again**

Run: `xcodebuild test -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' -only-testing:NemoNotchTests/CodexProviderTests 2>&1 | tail -30`
Expected: all 7 tests pass. (`SessionPhase.transition(to:)` validates the move via `canTransition` and returns `self` with a warning log on invalid moves, so transitions like `.processing → .idle` defined in `NemoNotch/Models/SessionPhase.swift:56` succeed.)

- [ ] **Step 5: Commit**

```bash
git add NemoNotch/Services/CodexProvider.swift NemoNotchTests/CodexProviderTests.swift
git commit -m "feat(codex): CodexProvider with phase transition tests"
```

---

## Task 6: Route Codex events in AICLIMonitorService

**Files:**
- Modify: `NemoNotch/Services/AICLIMonitorService.swift`

- [ ] **Step 1: Add codexProvider property and init**

Edit `NemoNotch/Services/AICLIMonitorService.swift` lines 5-45. After the existing `geminiProvider` declarations and instantiations, add Codex symmetric to them:

Final shape of the relevant section:

```swift
@MainActor
@Observable
final class AICLIMonitorService {
    let store: AISessionStore
    let claudeProvider: ClaudeProvider
    let geminiProvider: GeminiProvider
    let codexProvider: CodexProvider
    let hookServer: HookServer
    weak var hermesService: HermesService?

    var serverRunning = false

    init() {
        let store = AISessionStore()
        let claude = ClaudeProvider(store: store)
        let gemini = GeminiProvider(store: store)
        let codex = CodexProvider(store: store)
        self.store = store
        claudeProvider = claude
        geminiProvider = gemini
        codexProvider = codex
        hookServer = HookServer()

        claude.setHookServer(hookServer)
        gemini.setHookServer(hookServer)
        codex.setHookServer(hookServer)
        claude.scanExistingSessions()
        gemini.scanExistingSessions()

        if claude.isHookInstalled || gemini.isHookInstalled || codex.isHookInstalled {
            do {
                try HookInstaller.ensureScriptExists()
            } catch {
                LogService.warn("Failed to refresh hook script: \(error)", category: "AICLIMonitorService")
            }
        }

        hookServer.onEventReceived = { [weak self] event in
            self?.routeEvent(event)
        }
        hookServer.onReady = { [weak self] in
            self?.handleServerReady()
        }
    }
```

- [ ] **Step 2: Update `anyHookInstalled` computed property**

Edit the `anyHookInstalled` computed property (currently lines ~55-57):

```swift
var anyHookInstalled: Bool {
    claudeProvider.isHookInstalled || geminiProvider.isHookInstalled || codexProvider.isHookInstalled
}
```

- [ ] **Step 3: Update `installHooks()`**

```swift
func installHooks() {
    claudeProvider.installHooks()
    geminiProvider.installHooks()
    codexProvider.installHooks()
}
```

- [ ] **Step 4: Update `respondToPermission` switch**

```swift
func respondToPermission(sessionId: String, approved: Bool) {
    guard let session = store.get(sessionId) else { return }
    switch session.source {
    case .claude: claudeProvider.respondToPermission(sessionId: sessionId, approved: approved)
    case .gemini: geminiProvider.respondToPermission(sessionId: sessionId, approved: approved)
    case .codex: codexProvider.respondToPermission(sessionId: sessionId, approved: approved)
    }
}
```

- [ ] **Step 5: Add codex case to `routeEvent`**

Edit the `routeEvent` switch (currently lines ~90-107). Add the codex case before the default:

```swift
switch source {
case "hermes":
    hermesService?.handleHookEvent(event)
case "gemini":
    geminiProvider.handleEvent(event)
case "claude":
    claudeProvider.handleEvent(event)
case "codex":
    codexProvider.handleEvent(event)
default:
    // Final fallback: route by which provider owns the session.
    if let existing = store.get(event.sessionId ?? "") {
        switch existing.source {
        case .gemini: geminiProvider.handleEvent(event)
        case .claude: claudeProvider.handleEvent(event)
        case .codex: codexProvider.handleEvent(event)
        }
    } else {
        claudeProvider.handleEvent(event)
    }
}
```

- [ ] **Step 6: Update `handleServerReady`**

```swift
private func handleServerReady() {
    serverRunning = true
    try? HookInstaller.install(.claude)
    try? HookInstaller.install(.gemini)
    // NOTE: Codex hook is NOT auto-installed on server-ready.
    // User must explicitly opt in via Settings or AIChatTab provider card.
    claudeProvider.isHookInstalled = HookInstaller.isInstalled(.claude)
    geminiProvider.isHookInstalled = HookInstaller.isInstalled(.gemini)
    codexProvider.isHookInstalled = HookInstaller.isInstalled(.codex)
}
```

- [ ] **Step 7: Build and run all tests**

Run: `xcodebuild test -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' 2>&1 | tail -30`
Expected: build succeeds, all tests (including Task 4 + 5) pass.

- [ ] **Step 8: Commit**

```bash
git add NemoNotch/Services/AICLIMonitorService.swift
git commit -m "feat(codex): route hook events to CodexProvider"
```

---

## Task 7: AppSettings codexEnabled flag

**Files:**
- Modify: `NemoNotch/Models/AppSettings.swift`

- [ ] **Step 1: Add the storage key**

Edit `NemoNotch/Models/AppSettings.swift` lines 88-90:

```swift
static let claudeEnabledKey = "claudeEnabled"
static let geminiEnabledKey = "geminiEnabled"
static let hermesEnabledKey = "hermesEnabled"
static let codexEnabledKey = "codexEnabled"
```

- [ ] **Step 2: Add the property with didSet**

After `var hermesEnabled` (around line 100-102):

```swift
var codexEnabled: Bool {
    didSet { UserDefaults.standard.set(codexEnabled, forKey: Self.codexEnabledKey) }
}
```

- [ ] **Step 3: Add init value (default false)**

Edit the init block (around lines 162-163, after `hermesEnabled` init):

```swift
codexEnabled = UserDefaults.standard
    .object(forKey: Self.codexEnabledKey) as? Bool ?? false
```

**Rationale for default `false`:** Unlike Claude/Gemini (default `true`), Codex is opt-in because (a) most users haven't installed Codex CLI, and (b) the hook only fires after manual `/hooks` trust — we don't want to silently install hooks the user can never validate.

- [ ] **Step 4: Build to verify**

Run: `xcodebuild build -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' -quiet 2>&1 | tail -10`
Expected: build succeeds.

- [ ] **Step 5: Commit**

```bash
git add NemoNotch/Models/AppSettings.swift
git commit -m "feat(codex): add codexEnabled flag to AppSettings"
```

---

## Task 8: SettingsView Codex toggle

**Files:**
- Modify: `NemoNotch/Settings/SettingsView.swift`

- [ ] **Step 1: Locate existing Gemini toggle section**

Read `NemoNotch/Settings/SettingsView.swift` around line 275-280 (the section that toggles `appSettings.geminiEnabled`). Identify the structural container — usually a `Section` or `VStack` row.

- [ ] **Step 2: Add Codex toggle row after Gemini**

Mirror the Gemini structure. Insert immediately after the Gemini block:

```swift
HStack {
    Image("CodexIcon")
        .resizable()
        .frame(width: 18, height: 18)
    Text("ai.codex")
    Spacer()
    if aiService.codexProvider.isHookInstalled {
        Button("settings.uninstall") {
            aiService.codexProvider.uninstallHooks()
            appSettings.codexEnabled = false
        }
        .buttonStyle(.bordered)
    } else {
        Button("settings.install") {
            appSettings.codexEnabled = true
            aiService.codexProvider.installHooks()
        }
        .buttonStyle(.borderedProminent)
    }
}
if aiService.codexProvider.isHookInstalled
    && aiService.store.sessions(for: .codex).isEmpty {
    Text("ai.codex.pending_trust")
        .font(.caption)
        .foregroundStyle(.orange)
        .padding(.leading, 26)
}
```

(Exact view container/spacing should match the surrounding Claude/Gemini rows — read the file first and conform.)

- [ ] **Step 3: Build**

Run: `xcodebuild build -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' -quiet 2>&1 | tail -10`
Expected: build succeeds (the i18n keys `ai.codex` etc. will resolve to themselves in the absence of localization until Task 11 — that's fine).

- [ ] **Step 4: Commit**

```bash
git add NemoNotch/Settings/SettingsView.swift
git commit -m "feat(codex): add Codex install/uninstall row in Settings"
```

---

## Task 9: AIChatTab Codex integration + pending-trust card

**Files:**
- Modify: `NemoNotch/Tabs/AIChatTab.swift`

- [ ] **Step 1: Extend `allSessions` filter**

Edit `NemoNotch/Tabs/AIChatTab.swift` lines 16-23:

```swift
private var allSessions: [AISessionState] {
    aiService.store.sortedSessions.filter { session in
        switch session.source {
        case .claude: return appSettings.claudeEnabled
        case .gemini: return appSettings.geminiEnabled
        case .codex: return appSettings.codexEnabled
        }
    }
}
```

- [ ] **Step 2: Add codexKind computed property**

After `geminiKind` (line ~37):

```swift
private var codexKind: ProviderCardKind {
    Self.kind(
        enabled: appSettings.codexEnabled,
        installed: aiService.codexProvider.isHookInstalled
    )
}
```

- [ ] **Step 3: Update `hasAnyReadyProvider` and `hasRecoveryCards`**

```swift
private var hasAnyReadyProvider: Bool {
    claudeKind == .ready || geminiKind == .ready || codexKind == .ready
}

private var hasRecoveryCards: Bool {
    claudeKind != .ready || geminiKind != .ready || codexKind != .ready
}
```

- [ ] **Step 4: Add codexCount and update `hasMixedSources` + `consoleSummary`**

```swift
private var codexCount: Int {
    allSessions.count(where: { $0.source == .codex })
}

private var hasMixedSources: Bool {
    [claudeCount, geminiCount, codexCount].count(where: { $0 > 0 }) > 1
}
```

Update `consoleSummary` to include codex parts:

```swift
let sourceParts = hasMixedSources ? [
    claudeCount > 0 ? "Claude \(claudeCount)" : nil,
    geminiCount > 0 ? "Gemini \(geminiCount)" : nil,
    codexCount > 0 ? "Codex \(codexCount)" : nil,
].compactMap(\.self) : []
```

Update `consoleTitle` switch:

```swift
private var consoleTitle: String {
    switch dominantSource {
    case .claude: "Claude Code"
    case .gemini: "Gemini CLI"
    case .codex: "Codex"
    case .none: "AI Sessions"
    }
}
```

- [ ] **Step 5: Add Codex card in `recoveryCards`**

After the Gemini provider card (line ~158), add:

```swift
if codexKind != .ready {
    providerCard(
        source: .codex,
        name: "Codex",
        kind: codexKind
    ) {
        appSettings.codexEnabled = true
        if !aiService.codexProvider.isHookInstalled {
            aiService.codexProvider.installHooks()
        }
    }
}
if aiService.codexProvider.isHookInstalled
    && aiService.store.sessions(for: .codex).isEmpty
    && appSettings.codexEnabled {
    pendingTrustCard
}
```

- [ ] **Step 6: Define `pendingTrustCard`**

Add as a private computed view somewhere appropriate in the same file:

```swift
private var pendingTrustCard: some View {
    VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("ai.codex.pending_trust")
                .font(.system(size: 12, weight: .medium))
        }
        Text("ai.codex.trust_instruction")
            .font(.system(size: 11))
            .foregroundStyle(NotchTheme.textSecondary)
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("/hooks", forType: .string)
        } label: {
            Text("ai.codex.copy_trust_cmd")
                .font(.system(size: 11, weight: .semibold))
        }
        .buttonStyle(.bordered)
    }
    .padding(10)
    .notchCard(radius: 10, fill: NotchTheme.surface)
}
```

- [ ] **Step 7: Locate and extend `sourceIcon` helper**

Search for `sourceIcon` in the file (likely a private func taking `AISource`). Add codex case:

```swift
case .codex:
    Image("CodexIcon")
        .resizable()
        .aspectRatio(contentMode: .fit)
        .frame(width: size, height: size)
```

If `sourceIcon` is defined in a separate file (e.g., a helper), follow the import there.

- [ ] **Step 8: Build and smoke-test**

Run: `xcodebuild build -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' -quiet 2>&1 | tail -10`
Expected: build succeeds.

Launch the app, open notch → AI tab. Without Codex installed, expect to see a Codex card alongside Claude/Gemini in the recovery section.

- [ ] **Step 9: Commit**

```bash
git add NemoNotch/Tabs/AIChatTab.swift
git commit -m "feat(codex): Codex card and pending-trust UI in AIChatTab"
```

---

## Task 10: Badge filter and final compile-error sweep

**Files:**
- Modify: `NemoNotch/Notch/Badge/BadgeViewModel.swift`

- [ ] **Step 1: Add codex case to badge gate**

Edit `NemoNotch/Notch/Badge/BadgeViewModel.swift` lines 44-45 (and any surrounding switch):

```swift
case .claude: appSettings.claudeEnabled
case .gemini: appSettings.geminiEnabled
case .codex: appSettings.codexEnabled
```

- [ ] **Step 2: Build and grep for any remaining exhaustive-switch errors**

Run: `xcodebuild build -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' 2>&1 | rtk grep -E "error:|warning:.*switch must be exhaustive" | head -20`
Expected: empty output (no errors).

If errors remain, the build log will name the file/line — add `.codex` cases there using the same pattern.

- [ ] **Step 3: Run full test suite**

Run: `xcodebuild test -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' 2>&1 | tail -30`
Expected: all tests pass.

- [ ] **Step 4: Commit**

```bash
git add NemoNotch/Notch/Badge/BadgeViewModel.swift
git commit -m "feat(codex): filter badge sessions by codexEnabled"
```

---

## Task 11: i18n strings

**Files:**
- Modify: `NemoNotch/Localizable.xcstrings`

- [ ] **Step 1: Inspect existing entries**

Run: `rtk grep -A 6 '"ai.gemini"' NemoNotch/Localizable.xcstrings | head -20`
Note the JSON structure used for adding new strings (one localization object per key with `en` and `zh-Hans` variations).

- [ ] **Step 2: Add 5 new keys**

Edit `NemoNotch/Localizable.xcstrings`. Add these keys at the appropriate sorted position (the file is alphabetical by key):

| Key | en | zh-Hans |
|---|---|---|
| `ai.codex` | `Codex` | `Codex` |
| `ai.codex.install` | `Install Codex hooks` | `安装 Codex hooks` |
| `ai.codex.uninstall` | `Uninstall Codex hooks` | `卸载 Codex hooks` |
| `ai.codex.pending_trust` | `Hook installed — awaiting trust` | `Hook 已安装,等待信任` |
| `ai.codex.trust_instruction` | `Open Codex CLI and run /hooks to trust this hook.` | `在 Codex CLI 中执行 /hooks 信任此 hook。` |
| `ai.codex.copy_trust_cmd` | `Copy /hooks command` | `复制 /hooks 命令` |

JSON shape per key (modeled on the existing `ai.gemini` entry):

```json
"ai.codex" : {
  "localizations" : {
    "en" : {
      "stringUnit" : { "state" : "translated", "value" : "Codex" }
    },
    "zh-Hans" : {
      "stringUnit" : { "state" : "translated", "value" : "Codex" }
    }
  }
}
```

- [ ] **Step 3: Build and verify**

Run: `xcodebuild build -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' -quiet 2>&1 | tail -10`
Expected: build succeeds.

Launch app, switch system language to Chinese (System Settings → Language), open notch → see Codex strings localized.

- [ ] **Step 4: Commit**

```bash
git add NemoNotch/Localizable.xcstrings
git commit -m "i18n(codex): add Codex strings (en, zh-Hans)"
```

---

## Task 12: Documentation and merge-back

**Files:**
- Modify: `README.md`, `README_CN.md`, `CLAUDE.md`

- [ ] **Step 1: Update README.md AI providers section**

Locate the AI providers / features section in `README.md`. Add Codex alongside Claude / Gemini in:
- Feature list bullet
- Tech stack / supported CLIs paragraph
- (If present) AI Service Architecture mermaid diagram — add `CodexProvider` node parallel to `ClaudeCodeService` / `GeminiProvider`

- [ ] **Step 2: Update README_CN.md**

Same edits, Chinese.

- [ ] **Step 3: Update CLAUDE.md**

Locate the AI Service Architecture mermaid (around line 90-150). Add `CodexProvider` node:

```
CXS["CodexProvider<br/>AIProvider impl<br/>~/.codex/hooks.json"]
...
AIM --> CXS
```

Also add a row in the supporting prose about Codex.

- [ ] **Step 4: Commit**

```bash
git add README.md README_CN.md CLAUDE.md
git commit -m "docs(codex): document Codex provider in READMEs and CLAUDE.md"
```

- [ ] **Step 5: Final sanity check**

Run: `xcodebuild test -project NemoNotch.xcodeproj -scheme NemoNotch -destination 'platform=macOS' 2>&1 | tail -10`
Expected: tests pass.

Run: `git log --oneline develop..HEAD`
Expected: see the 12 commits in order: spec doc + 11 implementation tasks.

- [ ] **Step 6: Hand-test the install flow**

1. Launch NemoNotch (open from build product or via Xcode Run)
2. Settings → AI Providers → toggle Codex on → click Install
3. Verify `~/.codex/hooks.json` exists with expected 5 events
4. Open Codex CLI in a terminal: `cd ~/some-repo && codex`
5. Inside Codex, run `/hooks` — trust the NemoNotch hook
6. Send any prompt — verify NemoNotch's AIChatTab shows a Codex session with status changes
7. Quit Codex — verify session stays visible (Stop → .idle), removed after 30 min idle

- [ ] **Step 7: Open PR back to develop** (only when user explicitly approves merge)

```bash
git push -u origin feature/codex-provider
gh pr create --base develop --title "feat(codex): add Codex CLI provider (MVP)" --body "$(cat <<'EOF'
## Summary
- Add CodexProvider monitoring OpenAI Codex CLI via ~/.codex/hooks.json
- 5 hook events: SessionStart, UserPromptSubmit, PreToolUse, PostToolUse, Stop
- No JSONL parsing, no permission approval flow (MVP scope)
- Pending-trust UX: user must run /hooks in Codex CLI after install

Spec: docs/superpowers/specs/2026-05-26-codex-provider-design.md
Plan: docs/superpowers/plans/2026-05-26-codex-provider.md

## Test plan
- [x] HookInstaller unit tests pass
- [x] CodexProvider phase-transition tests pass
- [ ] Manual: Install Codex hook → /hooks trust → live Codex session shows in AIChatTab
- [ ] Manual: Uninstall Codex hook → ~/.codex/hooks.json no longer contains NemoNotch entries
- [ ] Manual: AppSettings codexEnabled survives app restart
EOF
)"
```

**Do NOT push or open a PR without explicit user approval.**

---

## Out of scope (do not implement in this plan)

- JSONL parsing of Codex session files (need to first discover Codex's session storage path and format)
- `PermissionRequest` interception and Allow/Deny UI
- `SubagentStart` / `SubagentStop` tracking (Codex multi-agent feature)
- `PreCompact` / `PostCompact` token counter reset
- Token usage display for Codex sessions
- Codex CLI install/version detection
