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

    @Test("armed request deadline fires on main actor, retires tracking, and cancels the connection")
    @MainActor
    func armedDeadlineFiresAndRetiresConnection() async throws {
        let server = HookServer()
        server.requestDeadlineSeconds = 0.03

        let connection = NWConnection(host: .ipv4(.loopback), port: 1, using: .tcp)
        server.armRequestDeadline(for: connection)
        #expect(server.pendingDeadlineCount == 1)

        try await Task.sleep(for: .milliseconds(120))
        #expect(server.pendingDeadlineCount == 0)
        #expect(server.activeConnectionCount == 0)
    }

    @Test("retireConnection cancels the pending deadline before it fires")
    @MainActor
    func retireConnectionClearsPendingDeadline() {
        let server = HookServer()
        server.requestDeadlineSeconds = 10

        let connection = NWConnection(host: .ipv4(.loopback), port: 1, using: .tcp)
        server.armRequestDeadline(for: connection)
        #expect(server.pendingDeadlineCount == 1)

        server.retireConnection(connection)
        #expect(server.pendingDeadlineCount == 0)
        #expect(server.activeConnectionCount == 0)
        connection.cancel()
    }
}
