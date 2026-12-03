import Foundation
@testable import NemoNotch
import Network
import Testing

/// Regression tests for the 2026-12-03 SIGTRAP crash in
/// `HookServer.armRequestDeadline(for:)`: under Swift 6, a `DispatchWorkItem`
/// constructed inside a `@MainActor` method inherits `@MainActor` isolation and
/// traps with `_dispatch_assert_queue_fail` if executed on a global queue.
@Suite("HookServerDeadline")
struct HookServerDeadlineTests {
    @Test("request deadline work item executes on the main thread")
    func deadlineRunsOnMainThread() async {
        let ranOnMain: Bool = await withCheckedContinuation { continuation in
            let item = DispatchWorkItem {
                continuation.resume(returning: Thread.isMainThread)
            }
            HookServer.scheduleRequestDeadline(after: 0.01, execute: item)
        }
        #expect(ranOnMain == true)
    }
}
