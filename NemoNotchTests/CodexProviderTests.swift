import Foundation
@testable import NemoNotch
import Testing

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

        try provider.handleEvent(makeEvent("SessionStart"))

        let session = try #require(store.get("test-session"))
        #expect(session.source == .codex)
        #expect(session.phase == .idle)
        #expect(session.cwd == "/tmp/test")
    }

    @Test
    func userPromptSubmitMovesToProcessing() throws {
        let store = AISessionStore()
        let provider = CodexProvider(store: store)

        try provider.handleEvent(makeEvent("SessionStart"))
        try provider.handleEvent(makeEvent("UserPromptSubmit", message: "hello world"))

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

        try provider.handleEvent(makeEvent("SessionStart"))
        try provider.handleEvent(makeEvent("PreToolUse", toolName: "shell", toolUseId: "t1"))

        let session = try #require(store.get("test-session"))
        #expect(session.currentTool == "shell")
        #expect(session.isPreToolUse == true)
    }

    @Test
    func postToolUseClearsPreFlag() throws {
        let store = AISessionStore()
        let provider = CodexProvider(store: store)

        try provider.handleEvent(makeEvent("SessionStart"))
        try provider.handleEvent(makeEvent("PreToolUse", toolName: "shell", toolUseId: "t1"))
        try provider.handleEvent(makeEvent("PostToolUse", toolName: "shell", toolUseId: "t1"))

        let session = try #require(store.get("test-session"))
        #expect(session.isPreToolUse == false)
        #expect(session.currentTool == nil)
    }

    @Test
    func stopMovesToWaitingForInput() throws {
        let store = AISessionStore()
        let provider = CodexProvider(store: store)

        try provider.handleEvent(makeEvent("SessionStart"))
        try provider.handleEvent(makeEvent("UserPromptSubmit", message: "hi"))
        try provider.handleEvent(makeEvent("Stop"))

        let session = try #require(store.get("test-session"))
        #expect(session.phase == .waitingForInput)
        #expect(session.currentTool == nil)
    }

    @Test
    func lastUserMessageIsTruncatedTo80() throws {
        let store = AISessionStore()
        let provider = CodexProvider(store: store)
        let long = String(repeating: "a", count: 200)

        try provider.handleEvent(makeEvent("SessionStart"))
        try provider.handleEvent(makeEvent("UserPromptSubmit", message: long))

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
