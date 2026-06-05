import AppKit

public enum RichText {
    /// Normalises a freshly captured rich selection for editing.
    ///
    /// When the clipboard source is HTML (browsers, many web editors), importing it
    /// into an `NSAttributedString` embeds the list marker as literal *text* — an
    /// ordered list becomes `"\t1\tFirst\n\t2\tSecond\n…"`. If that string is sent to
    /// the LLM, the model edits, renumbers, or drops those markers unpredictably, and
    /// on write-back the leftover marker text collides with the list's own
    /// auto-generated marker (the broken "3. • 3." rendering).
    ///
    /// Round-tripping through RTF — macOS's native rich representation — rebuilds the
    /// string *without* the marker text while keeping the `NSTextList` paragraph
    /// attribute (and bold/italic/underline/strikethrough/link). The list marker is
    /// then regenerated from that attribute at render time, so it can never double.
    /// Returns the input unchanged if the conversion fails.
    ///
    /// One more hazard, seen with Apple Notes: selecting a *single* item out of a
    /// numbered list yields a paragraph whose `paragraphStyle.textLists` holds **two**
    /// nested levels (an outer `disc` plus the inner `decimal`) even though it renders
    /// as a plain "1.". The RTF round-trip keeps the text clean but preserves both
    /// levels, so on paste Notes renders *both* markers ("• 1.") and treats the paste
    /// as a fresh sub-item, which also throws off the visible numbering. We therefore
    /// flatten every paragraph to its innermost (leaf) list level — the one whose
    /// marker the user actually sees — leaving a single, unambiguous list.
    public static func normalizedForEditing(_ string: NSAttributedString) -> NSAttributedString {
        guard string.length > 0 else { return string }
        let range = NSRange(location: 0, length: string.length)
        guard let rtf = try? string.data(from: range,
                                         documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]),
              let normalized = try? NSAttributedString(data: rtf,
                                                       options: [.documentType: NSAttributedString.DocumentType.rtf],
                                                       documentAttributes: nil)
        else { return stripLiteralMarkers(flattenNestedLists(string)) }
        return stripLiteralMarkers(flattenNestedLists(normalized))
    }

    /// Matches the literal list-marker prefix Apple Notes bakes into a copied list
    /// line. Selecting a single item of a Notes list yields a string like
    /// `"\t•\t\t1.\tThats…"` — the `•` and `1.` are real text characters, not an
    /// `NSTextList`, backed by an RTF list table with only *empty* `\listhybrid`
    /// entries (so `paragraphStyle.textLists` is empty). The prefix is a leading run
    /// of tab-delimited marker tokens — bullet glyphs (`•◦▪‣⁃○●·∙`) and/or ordered
    /// markers (`1.`, `a)`, …) — and always starts with a tab, which keeps it from
    /// matching ordinary typed text like "1. Buy milk".
    private static let literalMarkerPrefix = try! NSRegularExpression(
        pattern: #"^\t+(?:(?:[•◦▪‣⁃○●·∙]|\d+[.)]|[A-Za-z][.)])\t+)+"#)

    /// True when any line of the *plain* text begins with the literal tab-delimited
    /// list-marker prefix Apple Notes bakes into a copied list line (see
    /// `literalMarkerPrefix`). Used to tell that case apart from ordinary plain text:
    /// the markers must be stripped (via the normalized attributed string) before the
    /// LLM sees them, whereas ordinary text should be sent verbatim so its exact
    /// whitespace — blank lines an HTML round-trip would otherwise collapse — survives.
    /// The leading-tab anchor keeps it from firing on typed lists like "1. Buy milk".
    public static func hasLiteralMarkers(in plain: String) -> Bool {
        let ns = plain as NSString
        var found = false
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length),
                               options: .byParagraphs) { _, range, _, stop in
            if literalMarkerPrefix.firstMatch(in: plain, options: [.anchored], range: range) != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    /// Collapses any paragraph carrying more than one `NSTextList` down to its
    /// innermost level, so a spuriously nested list (Apple Notes' single-item copy)
    /// renders one marker instead of stacked ones. Paragraphs with zero or one list
    /// are returned untouched.
    static func flattenNestedLists(_ string: NSAttributedString) -> NSAttributedString {
        let mutable = NSMutableAttributedString(attributedString: string)
        let full = NSRange(location: 0, length: mutable.length)
        mutable.enumerateAttribute(.paragraphStyle, in: full, options: []) { value, range, _ in
            guard let paragraph = value as? NSParagraphStyle,
                  paragraph.textLists.count > 1,
                  let innermost = paragraph.textLists.last else { return }
            let flattened = paragraph.mutableCopy() as! NSMutableParagraphStyle
            flattened.textLists = [innermost]
            mutable.addAttribute(.paragraphStyle, value: flattened, range: range)
        }
        return mutable
    }

    /// Removes the literal list-marker prefix Apple Notes leaves in the text of a
    /// copied list line (see `literalMarkerPrefix`). Only paragraphs that have **no**
    /// real `NSTextList` are touched — a genuine list keeps its marker in the
    /// attribute, where it belongs, and must not be stripped. Stripping the literal
    /// glyphs stops them being sent to the LLM and pasted back on top of the list's
    /// own auto-marker (the "3. • 1." corruption); the line then replaces the
    /// selection cleanly and Notes keeps its own number.
    static func stripLiteralMarkers(_ string: NSAttributedString) -> NSAttributedString {
        let mutable = NSMutableAttributedString(attributedString: string)
        let ns = mutable.string as NSString
        var paragraphs: [NSRange] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length),
                               options: .byParagraphs) { _, range, _, _ in
            paragraphs.append(range)
        }
        // Delete back-to-front so earlier ranges stay valid as we mutate.
        for paragraph in paragraphs.reversed() where paragraph.length > 0 {
            let style = mutable.attribute(.paragraphStyle, at: paragraph.location,
                                          effectiveRange: nil) as? NSParagraphStyle
            if let lists = style?.textLists, !lists.isEmpty { continue }
            guard let match = literalMarkerPrefix.firstMatch(in: mutable.string,
                                                             options: [.anchored],
                                                             range: paragraph),
                  match.range.length > 0 else { continue }
            mutable.deleteCharacters(in: match.range)
        }
        return mutable
    }
}
