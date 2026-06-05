import Testing
import AppKit
@testable import NatifyCore

/// Covers the input-selection split that decides (a) what plain text the LLM sees and
/// (b) whether formatting is preserved on write-back — and in particular the
/// regression where an unformatted Notes list item reintroduced the "3. • 3."
/// corruption because its marker-stripped text was discarded.
@Suite("SelectionInput — what we send vs. what we preserve")
struct SelectionInputTests {
    @Test("No attributed flavour: the raw plain string is used as-is, nothing preserved")
    func plainOnly() {
        let resolved = SelectionInput.resolve(rawPlain: "hello world", attributed: nil)
        #expect(resolved.plain == "hello world")
        #expect(resolved.attributedToPreserve == nil)
    }

    @Test("Unformatted attributed capture: clean attr.string is the input, formatting NOT preserved")
    func unformattedPrefersCleanText() {
        // Mimics a single Apple Notes list item after normalization: the raw
        // pasteboard plain still carries the literal "• 3." marker, but the attributed
        // string's text is already clean and has no meaningful formatting.
        let rawPlain = "\t•\t\t3.\tomg the audacity"
        let clean = NSAttributedString(string: "omg the audacity")

        let resolved = SelectionInput.resolve(rawPlain: rawPlain, attributed: clean)

        // The clean attributed text — not the marker-laden raw plain — is sent to the
        // LLM, so the markers can't be echoed back on top of Notes' own auto-number.
        #expect(resolved.plain == "omg the audacity")
        #expect(!resolved.plain.contains("•"))
        #expect(!resolved.plain.contains("3."))
        // No meaningful formatting → keep the proven plain write paths.
        #expect(resolved.attributedToPreserve == nil)
    }

    @Test("Formatted attributed capture: clean attr.string is the input and formatting is preserved")
    func formattedIsPreserved() {
        let attr = NSMutableAttributedString(string: "buy milk")
        attr.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue,
                          range: NSRange(location: 0, length: 3))

        let resolved = SelectionInput.resolve(rawPlain: "buy milk", attributed: attr)

        #expect(resolved.plain == "buy milk")
        #expect(resolved.attributedToPreserve != nil)
    }
}
