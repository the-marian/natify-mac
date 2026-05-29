import Testing
@testable import NatifyCore

@Suite("TextPreview")
struct TextPreviewTests {
    @Test("Short strings pass through unchanged")
    func shortUnchanged() {
        #expect(TextPreview.format("hello", limit: 80) == "hello")
    }

    @Test("Empty string stays empty")
    func empty() {
        #expect(TextPreview.format("", limit: 80) == "")
    }

    @Test("Newlines are escaped to ⏎")
    func newlinesEscaped() {
        #expect(TextPreview.format("a\nb\nc", limit: 80) == "a⏎b⏎c")
    }

    @Test("A string exactly at the limit is not truncated")
    func exactlyAtLimit() {
        let s = String(repeating: "x", count: 5)
        #expect(TextPreview.format(s, limit: 5) == s)
    }

    @Test("A string over the limit is truncated with an ellipsis")
    func overLimitTruncated() {
        let s = String(repeating: "x", count: 6)
        #expect(TextPreview.format(s, limit: 5) == String(repeating: "x", count: 5) + "…")
    }

    @Test("Escaped newlines count toward the length before truncation")
    func newlineThenTruncate() {
        // "a\nb\nc" -> "a⏎b⏎c" (5 chars); limit 3 -> first 3 chars + ellipsis.
        #expect(TextPreview.format("a\nb\nc", limit: 3) == "a⏎b…")
    }
}
