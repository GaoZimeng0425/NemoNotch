import Foundation
@testable import NemoNotch
import Synchronization
import Testing

/// Regression tests for the 2026-12-03 CrashGuard concurrent-signal race:
/// when multiple threads fault simultaneously, a secondary thread hitting
/// `CrashGuard.handleSignal` previously called `SIG_DFL + raise` immediately,
/// killing the process before the owner thread finished writing the audit log
/// and spawning the relaunch helper.
@Suite("CrashGuardConcurrency", .serialized)
struct CrashGuardConcurrencyTests {
    @Test("a concurrent signal on another thread waits for the owner instead of terminating immediately")
    func concurrentOtherThreadWaitsInsteadOfKillingOwner() {
        CrashGuard.resetSignalGateForTesting()
        defer { CrashGuard.resetSignalGateForTesting() }

        var events: [String] = []
        CrashGuard.dispatchSignal(
            threadID: 1001,
            onOwner: {
                events.append("owner-start")
                // Simulate Thread B hitting SIGTRAP while Thread A is mid-read/spawn.
                CrashGuard.dispatchSignal(
                    threadID: 2002,
                    onOwner: { events.append("other-owner") },
                    onWait: { events.append("other-wait") },
                    onTerminate: { events.append("other-terminate-fallback") }
                )
                events.append("owner-spawn-done")
            },
            onWait: { events.append("owner-wait") },
            onTerminate: { events.append("owner-terminate") }
        )

        #expect(events == [
            "owner-start",
            "other-wait",
            "other-terminate-fallback",
            "owner-spawn-done",
            "owner-terminate",
        ])
    }

    @Test("same-thread re-entry terminates immediately without waiting (no self-deadlock)")
    func sameThreadReentryTerminatesWithoutWaiting() {
        CrashGuard.resetSignalGateForTesting()
        defer { CrashGuard.resetSignalGateForTesting() }

        var events: [String] = []
        CrashGuard.dispatchSignal(
            threadID: 1001,
            onOwner: {
                events.append("owner-start")
                CrashGuard.dispatchSignal(
                    threadID: 1001,
                    onOwner: { events.append("reentry-owner") },
                    onWait: { events.append("reentry-wait") },
                    onTerminate: { events.append("reentry-terminate") }
                )
            },
            onWait: { events.append("owner-wait") },
            onTerminate: { events.append("owner-terminate") }
        )

        #expect(events == [
            "owner-start",
            "reentry-terminate",
            "owner-terminate",
        ])
    }

    @Test("concurrent racers elect strictly one owner while all others wait")
    func concurrentRacersElectExactlyOneOwner() {
        CrashGuard.resetSignalGateForTesting()
        defer { CrashGuard.resetSignalGateForTesting() }

        let ownerCount = Atomic<Int>(0)
        let waitCount = Atomic<Int>(0)
        let terminateCount = Atomic<Int>(0)
        let racers = 16

        DispatchQueue.concurrentPerform(iterations: racers) { idx in
            CrashGuard.dispatchSignal(
                threadID: UInt(idx + 1),
                onOwner: { _ = ownerCount.add(1, ordering: .relaxed) },
                onWait: { _ = waitCount.add(1, ordering: .relaxed) },
                onTerminate: { _ = terminateCount.add(1, ordering: .relaxed) }
            )
        }

        #expect(ownerCount.load(ordering: .relaxed) == 1)
        #expect(waitCount.load(ordering: .relaxed) == racers - 1)
        #expect(terminateCount.load(ordering: .relaxed) == racers)
    }
}
