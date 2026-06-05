import Testing
import AppKit
@testable import NatifyCore

/// Reproduces the numbered-list corruption: a browser/HTML clipboard embeds list
/// markers as literal text ("\t1\tFirst…"), which then leak through the LLM and
/// collide with the list's own auto-generated marker on paste (the "3. • 3."
/// rendering). `RichText.normalizedForEditing` must strip that marker text while
/// keeping the list attribute.
@Suite("RichText — list marker normalization")
struct RichTextTests {
    /// Builds the attributed string the way the capture path does for an HTML
    /// clipboard: an ordered list whose markers are baked into the string.
    private static func capturedList() -> NSAttributedString {
        let html = """
        <ol>\
        <li>Thats what im talking about</li>\
        <li>This three list items should be enunerated</li>\
        <li>This last item should survive formating</li>\
        </ol>
        """
        return try! NSAttributedString(
            data: html.data(using: .utf8)!,
            options: [.documentType: NSAttributedString.DocumentType.html,
                      .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil)
    }

    private static func rtfRoundTrip(_ s: NSAttributedString) -> NSAttributedString {
        let data = try! s.data(from: NSRange(location: 0, length: s.length),
                               documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        return try! NSAttributedString(data: data,
                                       options: [.documentType: NSAttributedString.DocumentType.rtf],
                                       documentAttributes: nil)
    }

    private static func textListCount(_ s: NSAttributedString, at index: Int) -> Int {
        let style = s.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle
        return style?.textLists.count ?? 0
    }

    @Test("The raw HTML capture really does embed marker text (bug precondition)")
    func rawCaptureContainsMarkers() {
        // If this ever stops being true the corruption can't occur and the rest of
        // the suite is moot — so assert the precondition explicitly.
        #expect(Self.capturedList().string.contains("\t1\t"))
    }

    @Test("Normalization strips the marker text from the string")
    func normalizationStripsMarkers() {
        let normalized = RichText.normalizedForEditing(Self.capturedList())
        #expect(normalized.string == """
        Thats what im talking about
        This three list items should be enunerated
        This last item should survive formating

        """)
        #expect(!normalized.string.contains("\t1\t"))
        #expect(!normalized.string.contains("\t3\t"))
    }

    @Test("Normalization keeps the list attribute on every line")
    func normalizationKeepsList() {
        let normalized = RichText.normalizedForEditing(Self.capturedList())
        normalized.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: normalized.length), options: []) { value, _, _ in
            let lists = (value as? NSParagraphStyle)?.textLists ?? []
            #expect(lists.count == 1)
            #expect(lists.first?.markerFormat == .decimal)
        }
    }

    /// Reproduces the Apple Notes single-item case: selecting one line of a numbered
    /// list yields a paragraph whose `textLists` is nested two levels deep (outer
    /// `disc` + inner `decimal`) though it renders as a plain "1.". Left alone, the
    /// paste stacks both markers ("• 1.") and mis-numbers the item.
    private static func nestedSingleItem() -> NSAttributedString {
        let outer = NSTextList(markerFormat: .disc, options: 0)
        let inner = NSTextList(markerFormat: .decimal, options: 0)
        let style = NSMutableParagraphStyle()
        style.textLists = [outer, inner]
        return NSAttributedString(string: "Thats what im talking about\n",
                                  attributes: [.paragraphStyle: style])
    }

    @Test("A spuriously nested single list item flattens to one marker")
    func nestedListFlattensToInnermost() {
        let normalized = RichText.normalizedForEditing(Self.nestedSingleItem())
        #expect(normalized.string == "Thats what im talking about\n")
        var seen = 0
        normalized.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: normalized.length), options: []) { value, _, _ in
            let lists = (value as? NSParagraphStyle)?.textLists ?? []
            #expect(lists.count == 1)
            #expect(lists.first?.markerFormat == .decimal)
            seen += 1
        }
        #expect(seen == 1)
    }

    @Test("A single, non-nested list level is left untouched")
    func singleLevelListUnchanged() {
        let list = NSTextList(markerFormat: .decimal, options: 0)
        let style = NSMutableParagraphStyle()
        style.textLists = [list]
        let single = NSAttributedString(string: "Just one item\n", attributes: [.paragraphStyle: style])

        let normalized = RichText.normalizedForEditing(single)
        normalized.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: normalized.length), options: []) { value, _, _ in
            let lists = (value as? NSParagraphStyle)?.textLists ?? []
            #expect(lists.count == 1)
            #expect(lists.first?.markerFormat == .decimal)
        }
    }

    @Test("End to end: a polished rewrite pastes back as a clean single-marker list")
    func endToEndNoDoubling() {
        // Capture → normalize → (LLM polishes the clean text) → re-apply formatting
        // → serialise to RTF → re-import (what the target app would render).
        let normalized = RichText.normalizedForEditing(Self.capturedList())
        let polished = normalized.string
            .replacingOccurrences(of: "Thats what im", with: "That's what I'm")
            .replacingOccurrences(of: "This three", with: "These three")
            .replacingOccurrences(of: "enunerated", with: "enumerated")
            .replacingOccurrences(of: "formating", with: "formatting")

        let styled = AttributeTransfer.reapply(normalized, polishedPlain: polished)
        let pasted = Self.rtfRoundTrip(styled)

        // The corrected text, with no marker characters leaked into the string.
        #expect(pasted.string == """
        That's what I'm talking about
        These three list items should be enumerated
        This last item should survive formatting

        """)
        #expect(!pasted.string.contains("\t1\t"))

        // Crucially: every paragraph has exactly one list level — never the stacked
        // markers ("3. • 3.") that the bug produced.
        pasted.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: pasted.length), options: []) { value, _, _ in
            let lists = (value as? NSParagraphStyle)?.textLists ?? []
            #expect(lists.count == 1)
            #expect(lists.first?.markerFormat == .decimal)
        }
    }
}
