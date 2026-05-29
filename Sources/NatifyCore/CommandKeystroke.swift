import Carbon.HIToolbox
import CoreGraphics

/// One synthetic keyboard event: which virtual key, whether it's a press or a
/// release, and the modifier flags asserted at that instant.
struct SyntheticKeyEvent: Equatable {
    let keyCode: CGKeyCode
    let keyDown: Bool
    let flags: CGEventFlags
}

/// Builds the event sequence for a ⌘-modified keystroke (⌘C, ⌘V, …).
///
/// Why this is a separate, pure type: the modifier flags on a `CGEvent` are
/// *absolute* — each event declares the full modifier state at that moment, and
/// `.combinedSessionState` ends up reflecting the last event posted. Stamping
/// `.maskCommand` onto a bare letter key-up (with no Command key-up of its own)
/// therefore leaves Command asserted in the session state indefinitely, so the
/// next `waitForModifierKeysReleased` reads a phantom held Command and spins out
/// its whole timeout (the ~250 ms pre-⌘V stall this fixed). The sequence here
/// brackets the letter with an explicit Command press/release whose final event
/// clears all flags, leaving the session modifier state clean.
///
/// Pulling it out of the OS-posting path lets `CommandKeystrokeTests` pin that
/// invariant — every asserted modifier is released, final flags are empty —
/// without synthesising real events against live OS state.
enum CommandKeystroke {
    /// Virtual key code for the left Command key.
    static let commandKeyCode = CGKeyCode(kVK_Command)

    /// The ordered events to post for `⌘<keyCode>`: Command down, letter down,
    /// letter up, Command up (the last clearing all flags).
    static func events(for keyCode: CGKeyCode) -> [SyntheticKeyEvent] {
        [
            SyntheticKeyEvent(keyCode: commandKeyCode, keyDown: true, flags: .maskCommand),
            SyntheticKeyEvent(keyCode: keyCode, keyDown: true, flags: .maskCommand),
            SyntheticKeyEvent(keyCode: keyCode, keyDown: false, flags: .maskCommand),
            SyntheticKeyEvent(keyCode: commandKeyCode, keyDown: false, flags: []),
        ]
    }
}
