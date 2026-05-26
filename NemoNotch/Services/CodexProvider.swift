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
                session.phase = session.phase.transition(to: .waitingForInput)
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
