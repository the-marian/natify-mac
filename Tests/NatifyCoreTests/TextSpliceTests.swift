import Testing
import Foundation
@testable import NatifyCore

@Suite("TextSplice")
struct TextSpliceTests {
    // Each row: full text, (location, length), replacement, expected text, expected cursor.
    @Test(arguments: [
        // Replace a word in the middle.
        ("the quick fox", CFRange(location: 4, length: 5), "lazy", "the lazy fox", 8),
        // Replace at the very start.
        ("hello world", CFRange(location: 0, length: 5), "hi", "hi world", 2),
        // Replace at the very end.
        ("hello world", CFRange(location: 6, length: 5), "there", "hello there", 11),
        // Replace the entire string.
        ("abc", CFRange(location: 0, length: 3), "xyz", "xyz", 3),
        // Zero-length selection = pure insertion; cursor lands after inserted text.
        ("abcd", CFRange(location: 2, length: 0), "XY", "abXYcd", 4),
        // Insertion at the end.
        ("abc", CFRange(location: 3, length: 0), "!", "abc!", 4),
        // Empty replacement = deletion; cursor at deletion point.
        ("abcdef", CFRange(location: 1, length: 3), "", "aef", 1),
    ] as [(String, CFRange, String, String, Int)])
    func splicesInBounds(full: String, range: CFRange, replacement: String,
                         expectedText: String, expectedCursor: Int) {
        let result = TextSplice.apply(fullText: full, range: range, replacement: replacement)
        #expect(result?.text == expectedText)
        #expect(result?.cursor == expectedCursor)
    }

    @Test("Emoji uses UTF-16 indices and the cursor counts UTF-16 units")
    func emojiCursorMath() {
        // "👋" is one extended grapheme but two UTF-16 code units. The AX range is
        // in UTF-16 units, so selecting it is length 2, and a replacement of an
        // emoji that is itself 2 units leaves the cursor at the same offset.
        let full = "hi 👋 there"               // UTF-16: h i ' ' 👋(2) ' ' t h e r e
        let waveStart = ("hi " as NSString).length // 3
        let result = TextSplice.apply(fullText: full,
                                      range: CFRange(location: waveStart, length: 2),
                                      replacement: "🎉")
        #expect(result?.text == "hi 🎉 there")
        #expect(result?.cursor == waveStart + 2) // 🎉 is also 2 UTF-16 units
    }

    @Test("Out-of-bounds and negative ranges return nil instead of crashing")
    func rejectsBadRanges() {
        let full = "abc" // NSString length 3
        #expect(TextSplice.apply(fullText: full, range: CFRange(location: 2, length: 5), replacement: "x") == nil)
        #expect(TextSplice.apply(fullText: full, range: CFRange(location: 4, length: 0), replacement: "x") == nil)
        #expect(TextSplice.apply(fullText: full, range: CFRange(location: -1, length: 1), replacement: "x") == nil)
        #expect(TextSplice.apply(fullText: full, range: CFRange(location: 0, length: -1), replacement: "x") == nil)
    }

    @Test("Selecting the full length exactly is in bounds")
    func fullLengthBoundary() {
        let full = "abc"
        let result = TextSplice.apply(fullText: full, range: CFRange(location: 3, length: 0), replacement: "d")
        #expect(result?.text == "abcd")
        #expect(result?.cursor == 4)
    }
}
