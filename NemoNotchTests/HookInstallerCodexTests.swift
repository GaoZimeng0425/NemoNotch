import Foundation
@testable import NemoNotch
import Testing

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
