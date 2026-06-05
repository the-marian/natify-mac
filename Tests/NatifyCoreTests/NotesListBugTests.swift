import Testing
import AppKit
@testable import NatifyCore

/// Reproduces the Apple Notes numbered-list corruption from the **real bytes** Notes
/// writes to the clipboard.
///
/// When you select a single line of a numbered list in Notes and ⌘C, Notes does NOT
/// hand over an `NSTextList` attribute. Instead it bakes the marker glyphs straight
/// into the text as literal characters — `\t•\t\t1.\t` — backed by an RTF whose list
/// table holds only *empty* `\listhybrid` entries (no levels). So the captured
/// attributed string is:
///
///     "\t•\t\t1.\tThats what im talking about\n"   with textLists == 0
///
/// This defeats every list-aware defense in the pipeline:
///   * `RichText.normalizedForEditing`'s RTF round-trip only strips markers tied to a
///     real list definition (`\listtext`); these are plain text, so they survive.
///   * Anything that inspects `paragraphStyle.textLists` is a no-op — there are none.
///   * `RichFormatting.hasMeaningful` still returns true (the word "what" is
///     underlined), so the rich path runs and sends the marker-laden string to the
///     LLM as `plain = attr.string`. The literal `•` / `1.` then get pasted back on
///     top of the list's own auto-marker, rendering the broken `3. • 1.` line.
///
/// The fixture below is the verbatim `public.rtf` flavor captured from Notes for the
/// line `1. Thats what im talking about` (with "what" underlined).
@Suite("Apple Notes numbered-list corruption (real clipboard bytes)")
struct NotesListBugTests {
    /// Base64 of the exact `public.rtf` bytes Apple Notes placed on the pasteboard.
    private static let notesRTFBase64 = "e1xydGYxXGFuc2lcYW5zaWNwZzEyNTJcY29jb2FydGYyODcwClxjb2NvYXRleHRzY2FsaW5nMFxjb2NvYXBsYXRmb3JtMHtcZm9udHRibFxmMFxmbmlsXGZjaGFyc2V0MCBNZW5sby1SZWd1bGFyO1xmMVxmbmlsXGZjaGFyc2V0MCBBcHBsZVN5c3RlbVVJRm9udDt9CntcY29sb3J0Ymw7XHJlZDI1NVxncmVlbjI1NVxibHVlMjU1O30Ke1wqXGV4cGFuZGVkY29sb3J0Ymw7O30Ke1wqXGxpc3R0YWJsZXtcbGlzdFxsaXN0dGVtcGxhdGVpZDFcbGlzdGh5YnJpZHtcbGlzdG5hbWUgO31cbGlzdGlkMX0Ke1xsaXN0XGxpc3R0ZW1wbGF0ZWlkMlxsaXN0aHlicmlke1xsaXN0bmFtZSA7fVxsaXN0aWQyfQp7XGxpc3RcbGlzdHRlbXBsYXRlaWQzXGxpc3RoeWJyaWR7XGxpc3RuYW1lIDt9XGxpc3RpZDN9CntcbGlzdFxsaXN0dGVtcGxhdGVpZDRcbGlzdGh5YnJpZHtcbGlzdG5hbWUgO31cbGlzdGlkNH0Ke1xsaXN0XGxpc3R0ZW1wbGF0ZWlkNVxsaXN0aHlicmlke1xsaXN0bmFtZSA7fVxsaXN0aWQ1fQp7XGxpc3RcbGlzdHRlbXBsYXRlaWQ2XGxpc3RoeWJyaWR7XGxpc3RuYW1lIDt9XGxpc3RpZDZ9fQp7XCpcbGlzdG92ZXJyaWRldGFibGV7XGxpc3RvdmVycmlkZVxsaXN0aWQxXGxpc3RvdmVycmlkZWNvdW50MFxsczF9e1xsaXN0b3ZlcnJpZGVcbGlzdGlkMlxsaXN0b3ZlcnJpZGVjb3VudDBcbHMyfXtcbGlzdG92ZXJyaWRlXGxpc3RpZDNcbGlzdG92ZXJyaWRlY291bnQwXGxzM317XGxpc3RvdmVycmlkZVxsaXN0aWQ0XGxpc3RvdmVycmlkZWNvdW50MFxsczR9e1xsaXN0b3ZlcnJpZGVcbGlzdGlkNVxsaXN0b3ZlcnJpZGVjb3VudDBcbHM1fXtcbGlzdG92ZXJyaWRlXGxpc3RpZDZcbGlzdG92ZXJyaWRlY291bnQwXGxzNn19ClxkZWZ0YWI1NjAKXHBhcmRccGFyZGVmdGFiNTYwXHBhcnRpZ2h0ZW5mYWN0b3IwCgpcZjBcZnMxOCBcY2YwIAlcJzk1CQpcZjFcZnMyNiBcQXBwbGVUeXBlU2VydmljZXNcQXBwbGVUeXBlU2VydmljZXNGMjI5Mzc3NFxBcHBsZVR5cGVTZXJ2aWNlc0YzOTMyMTYgCTEuCVxBcHBsZVR5cGVTZXJ2aWNlc1xBcHBsZVR5cGVTZXJ2aWNlc0YyMjkzNzc0IFRoYXRzIFx1bCB3aGF0XHVsbm9uZSAgaW0gdGFsa2luZyBhYm91dFwKfQ=="

    /// Parses the fixture the way `AccessibilityManager.readAttributedString` does:
    /// `readObjects(forClasses: [NSAttributedString.self])` off the pasteboard.
    private static func capturedFromNotes() -> NSAttributedString {
        let data = Data(base64Encoded: notesRTFBase64)!
        let pb = NSPasteboard(name: .init("NotesListBugTests"))
        pb.clearContents()
        pb.declareTypes([.rtf], owner: nil)
        pb.setData(data, forType: .rtf)
        return pb.readObjects(forClasses: [NSAttributedString.self], options: nil)!.first as! NSAttributedString
    }

    @Test("Notes bakes the list markers into the text with NO list attribute (the trap)")
    func markersAreLiteralTextNotAList() {
        let captured = Self.capturedFromNotes()

        // The marker glyphs are literal characters in the string…
        #expect(captured.string.contains("•"))
        #expect(captured.string.contains("1."))
        #expect(captured.string.contains("Thats what im talking about"))

        // …and there is no NSTextList anywhere, so every list-aware fix is a no-op.
        var totalLists = 0
        captured.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: captured.length), options: []) { value, _, _ in
            totalLists += (value as? NSParagraphStyle)?.textLists.count ?? 0
        }
        #expect(totalLists == 0)
    }

    @Test("The rich path is taken (underline), so the marker-laden text is what we send/paste")
    func richPathSendsMarkersThrough() {
        let captured = Self.capturedFromNotes()

        // hasMeaningful is true because "what" is underlined — so writeNatified takes
        // the formatting-preserving branch and uses attr.string as the LLM input.
        #expect(RichFormatting.hasMeaningful(captured))
    }

    @Test("normalizedForEditing strips the literal markers (the fix)")
    func normalizationStripsLiteralMarkers() {
        let normalized = RichText.normalizedForEditing(Self.capturedFromNotes())

        // The marker glyphs Notes baked into the text are gone: they were plain text,
        // not a list definition, so they would otherwise have been sent to the LLM and
        // pasted back on top of Notes' own auto-marker — the "3. • 1. …" corruption.
        #expect(!normalized.string.contains("•"))
        // No literal ordered marker either, and no leading tabs left behind.
        #expect(!normalized.string.contains("1."))
        #expect(!normalized.string.hasPrefix("\t"))
        // The actual content survives untouched.
        #expect(normalized.string.contains("Thats what im talking about"))
        // …and "what" is still underlined, so the rich path still preserves it.
        let whatRange = (normalized.string as NSString).range(of: "what")
        #expect(normalized.attribute(.underlineStyle, at: whatRange.location, effectiveRange: nil) != nil)
    }
}
