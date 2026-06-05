import Testing
import AppKit
@testable import NatifyCore

@Suite("AttributeTransfer")
struct AttributeTransferTests {
    private static let underline = NSUnderlineStyle.single.rawValue

    @Test("An edit inside a styled span keeps that span's formatting")
    func editInsideStyledSpan() {
        // "teh cat" with "cat" underlined → polished "the cat".
        let original = NSMutableAttributedString(string: "teh cat")
        original.addAttribute(.underlineStyle, value: Self.underline, range: NSRange(location: 4, length: 3))

        let result = AttributeTransfer.reapply(original, polishedPlain: "the cat")

        #expect(result.string == "the cat")
        // "cat" is still at 4..<7 and still underlined; the leading word is not.
        #expect(result.attribute(.underlineStyle, at: 4, effectiveRange: nil) as? Int == Self.underline)
        #expect(result.attribute(.underlineStyle, at: 0, effectiveRange: nil) == nil)
    }

    @Test("Inserted characters inherit their neighbour's formatting")
    func insertedCharsInherit() {
        // Whole word underlined; polish inserts an apostrophe and recapitalises.
        let original = NSMutableAttributedString(string: "im")
        original.addAttribute(.underlineStyle, value: Self.underline, range: NSRange(location: 0, length: 2))

        let result = AttributeTransfer.reapply(original, polishedPlain: "I'm")

        #expect(result.string == "I'm")
        for i in 0..<3 {
            #expect(result.attribute(.underlineStyle, at: i, effectiveRange: nil) as? Int == Self.underline)
        }
    }

    @Test("A link survives an edit elsewhere in the text")
    func linkPreserved() {
        let original = NSMutableAttributedString(string: "see here pls")
        let linkRange = (original.string as NSString).range(of: "here")
        original.addAttribute(.link, value: URL(string: "https://example.com")!, range: linkRange)

        let result = AttributeTransfer.reapply(original, polishedPlain: "see here please")

        let resultLink = (result.string as NSString).range(of: "here")
        #expect(result.attribute(.link, at: resultLink.location, effectiveRange: nil) != nil)
        // The unrelated trailing word carries no link.
        #expect(result.attribute(.link, at: result.length - 1, effectiveRange: nil) == nil)
    }

    @Test("Multi-unit characters (emoji) keep their formatting when retained")
    func emojiRetainsFormatting() {
        let original = NSMutableAttributedString(string: "hi 🧋")
        let emojiRange = (original.string as NSString).range(of: "🧋") // length 2 in UTF-16
        original.addAttribute(.underlineStyle, value: Self.underline, range: emojiRange)

        let result = AttributeTransfer.reapply(original, polishedPlain: "hello 🧋")

        let resultEmoji = (result.string as NSString).range(of: "🧋")
        #expect(result.attribute(.underlineStyle, at: resultEmoji.location, effectiveRange: nil) as? Int == Self.underline)
    }

    @Test("Paragraph styles (e.g. list) transfer across line breaks")
    func paragraphStyleTransfers() {
        let style = NSMutableParagraphStyle()
        style.headIndent = 24 // stand-in for any paragraph-level styling
        let original = NSMutableAttributedString(string: "one\ntwo")
        original.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: 7))

        let result = AttributeTransfer.reapply(original, polishedPlain: "one\ntwo!")

        let para = result.attribute(.paragraphStyle, at: result.length - 1, effectiveRange: nil) as? NSParagraphStyle
        #expect(para?.headIndent == 24)
    }

    @Test("Each paragraph keeps a single, uniform paragraph style (no doubled list markers)")
    func paragraphStylesStayUniform() {
        // Three lines, each with a distinct paragraph style (stand-ins for distinct
        // list levels). Edits change the length of every line.
        let original = NSMutableAttributedString(string: "item one\nitem two\nitem three")
        let styles = (0..<3).map { i -> NSMutableParagraphStyle in
            let s = NSMutableParagraphStyle()
            s.headIndent = CGFloat((i + 1) * 10)
            return s
        }
        let ns = original.string as NSString
        let ranges = [ns.range(of: "item one\n"), ns.range(of: "item two\n"), ns.range(of: "item three")]
        for (style, range) in zip(styles, ranges) {
            original.addAttribute(.paragraphStyle, value: style, range: range)
        }

        let result = AttributeTransfer.reapply(original, polishedPlain: "Item one!\nItem two!\nItem three!")

        // Each output paragraph must carry exactly one paragraph style across all of
        // its characters, matching the source line's headIndent.
        let expected: [CGFloat] = [10, 20, 30]
        let outNS = result.string as NSString
        let outRanges = [outNS.range(of: "Item one!\n"), outNS.range(of: "Item two!\n"), outNS.range(of: "Item three!")]
        for (indent, range) in zip(expected, outRanges) {
            for i in range.location..<(range.location + range.length) {
                let style = result.attribute(.paragraphStyle, at: i, effectiveRange: nil) as? NSParagraphStyle
                #expect(style?.headIndent == indent)
            }
        }
    }

    @Test("Empty original yields plain text without crashing")
    func emptyOriginal() {
        let result = AttributeTransfer.reapply(NSAttributedString(string: ""), polishedPlain: "abc")
        #expect(result.string == "abc")
        #expect(result.attribute(.underlineStyle, at: 0, effectiveRange: nil) == nil)
    }
}
