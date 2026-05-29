import Foundation

/// Spin-waits for keyboard modifier keys to clear before we synthesise a
/// `⌘`-keystroke, so the trigger hotkey's held modifiers (e.g. ⌥ from ⌥F) don't
/// contaminate the synthetic event.
///
/// The loop is its own type so it can be unit-tested without touching live OS
/// state, and so the modifier source is injectable. The key invariant — proven by
/// `ModifierGateTests` and required by the bug this fixed — is that `isHeld` is
/// re-read every poll, so a release that happens *while the wait is spinning*
/// (the user lifting the key, surfaced by the OS on another thread) is observed
/// immediately rather than missed until the timeout.
enum ModifierGate {
    /// Re-reads `isHeld` every `poll` until it reports clear or `timeout` elapses.
    /// Returns true if the modifiers cleared, false if it timed out.
    static func waitUntilClear(
        timeout: TimeInterval,
        poll: TimeInterval = 0.002,
        now: () -> Date = Date.init,
        sleep: (UInt32) -> Void = { usleep($0) },
        isHeld: () -> Bool
    ) -> Bool {
        guard isHeld() else { return true }
        let deadline = now().addingTimeInterval(timeout)
        while now() < deadline {
            if !isHeld() { return true }
            sleep(UInt32(poll * 1_000_000))
        }
        return !isHeld()
    }
}
