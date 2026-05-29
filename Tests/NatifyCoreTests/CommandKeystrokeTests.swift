import Testing
import CoreGraphics
@testable import NatifyCore

@Suite("CommandKeystroke")
struct CommandKeystrokeTests {
    /// Virtual key code for the "C" key (kVK_ANSI_C), used as a stand-in letter so
    /// the test needn't import Carbon.
    private let letter: CGKeyCode = 8

    @Test("Brackets the letter with a real Command press and a real Command release")
    func bracketsCommand() {
        let events = CommandKeystroke.events(for: letter)
        let cmd = CommandKeystroke.commandKeyCode
        #expect(events.contains(SyntheticKeyEvent(keyCode: cmd, keyDown: true, flags: .maskCommand)))
        // A genuine Command key-up — not just a letter-up that drops the flag — is
        // what tells the window server Command is no longer held.
        #expect(events.contains(where: { $0.keyCode == cmd && !$0.keyDown }))
    }

    @Test("Presses and releases the target letter while Command is held")
    func togglesLetter() {
        let events = CommandKeystroke.events(for: letter)
        #expect(events.contains(where: { $0.keyCode == letter && $0.keyDown && $0.flags.contains(.maskCommand) }))
        #expect(events.contains(where: { $0.keyCode == letter && !$0.keyDown }))
    }

    @Test("Ends with empty flags so the session modifier state is left clean")
    func endsWithCleanFlags() {
        // The regression guard. CGEvent flags are absolute, so the last posted event
        // dictates the resulting .combinedSessionState. The old two-event sequence
        // ended on a letter key-up still carrying .maskCommand, leaving a phantom
        // held Command that made the next modifier wait spin to timeout. The final
        // event must be a Command release with no flags set.
        let events = CommandKeystroke.events(for: letter)
        #expect(events.last?.flags == [])
        #expect(events.last?.keyCode == CommandKeystroke.commandKeyCode)
        #expect(events.last?.keyDown == false)
    }
}
