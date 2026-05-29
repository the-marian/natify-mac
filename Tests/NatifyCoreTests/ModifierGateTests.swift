import Testing
import Foundation
@testable import NatifyCore

@Suite("ModifierGate")
struct ModifierGateTests {
    /// Lock-guarded boolean shared between the waiting thread and the thread that
    /// flips it, standing in for the live hardware modifier state. (The deployment
    /// target is macOS 13, so `Synchronization.Atomic` isn't available.)
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var held: Bool
        init(_ held: Bool) { self.held = held }
        var value: Bool {
            get { lock.lock(); defer { lock.unlock() }; return held }
            set { lock.lock(); defer { lock.unlock() }; held = newValue }
        }
    }

    @Test("Returns promptly when the modifier is released from another thread mid-wait")
    func observesCrossThreadRelease() {
        let flag = Flag(true)
        // Simulate the user lifting the key (the OS updating modifier state)
        // while the wait is already spinning on this thread.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { flag.value = false }

        let start = Date()
        let cleared = ModifierGate.waitUntilClear(timeout: 1.0) { flag.value }
        let elapsed = Date().timeIntervalSince(start)

        #expect(cleared)
        // It saw the release and returned — it did NOT spin to the 1 s timeout, the
        // exact failure a thread-stale source like `NSEvent.modifierFlags` exhibits.
        #expect(elapsed < 0.3)
    }

    @Test("Returns immediately when modifiers are already clear")
    func alreadyClear() {
        let start = Date()
        let cleared = ModifierGate.waitUntilClear(timeout: 1.0) { false }
        #expect(cleared)
        #expect(Date().timeIntervalSince(start) < 0.05)
    }

    @Test("Times out and reports not-cleared when the modifier is never released")
    func timesOut() {
        let start = Date()
        let cleared = ModifierGate.waitUntilClear(timeout: 0.1) { true }
        let elapsed = Date().timeIntervalSince(start)

        #expect(!cleared)
        #expect(elapsed >= 0.1)
    }
}
