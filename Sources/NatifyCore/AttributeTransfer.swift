import Foundation

/// Re-applies the formatting of an original attributed string onto a polished
/// plain-text rewrite, so a "polish" pass that only edits the visible text keeps
/// the source's lists, bold/italic, underline, links, etc.
///
/// The LLM never sees the markup — it edits plain text. We then align the
/// original and polished strings by a UTF-16 diff (NSAttributedString is indexed
/// in UTF-16 code units, so we diff at that granularity to stay correct across
/// emoji and other multi-unit characters). Each retained code unit keeps the
/// attributes it had in the original; each inserted unit inherits its nearest
/// retained neighbour. Because polishing makes small edits, almost everything is
/// retained and maps 1:1.
///
/// Character attributes (bold, underline, link, …) are transferred per unit, but
/// the paragraph style — which carries `NSTextList` list info — is then forced
/// uniform across each paragraph. A paragraph holding two different paragraph
/// styles renders as broken, doubled list markers ("3. • 3."), which is exactly
/// what a per-unit copy produces when the diff misaligns at a paragraph boundary.
public enum AttributeTransfer {
    public static func reapply(_ original: NSAttributedString, polishedPlain: String) -> NSAttributedString {
        let result = NSMutableAttributedString(string: polishedPlain)
        let newUnits = Array(polishedPlain.utf16)
        guard original.length > 0, !newUnits.isEmpty else { return result }

        let oldUnits = Array(original.string.utf16)
        let map = retainMap(old: oldUnits, new: newUnits)

        // First retained old index, used for any leading inserted units that have
        // no preceding neighbour to inherit from.
        guard let firstOld = map.compactMap({ $0 }).first else { return result }

        // For each new unit, resolve the old index whose attributes it should take:
        // its own (if retained), else the most recent retained one, else `firstOld`.
        var lastOld = -1
        for j in 0..<newUnits.count {
            let source: Int
            if let oi = map[j] {
                lastOld = oi
                source = oi
            } else {
                source = lastOld >= 0 ? lastOld : firstOld
            }
            let attrs = original.attributes(at: source, effectiveRange: nil)
            result.setAttributes(attrs, range: NSRange(location: j, length: 1))
        }

        normalizeParagraphStyles(from: original, into: result)
        return result
    }

    /// Re-applies one paragraph style per output paragraph so list markers and
    /// indentation stay consistent. When the paragraph counts match (the prompt
    /// keeps line breaks, so they normally do) each output paragraph takes the
    /// style of the matching source paragraph; otherwise it is made uniform using
    /// its own first character's style.
    private static func normalizeParagraphStyles(from original: NSAttributedString, into result: NSMutableAttributedString) {
        let origParagraphs = paragraphRanges(of: original.string)
        let newParagraphs = paragraphRanges(of: result.string)
        let aligned = origParagraphs.count == newParagraphs.count

        for (i, paragraph) in newParagraphs.enumerated() {
            guard paragraph.length > 0, paragraph.location < result.length else { continue }

            let style: Any?
            if aligned {
                let source = origParagraphs[i].location
                style = source < original.length
                    ? original.attribute(.paragraphStyle, at: source, effectiveRange: nil)
                    : nil
            } else {
                style = result.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil)
            }

            if let style {
                result.addAttribute(.paragraphStyle, value: style, range: paragraph)
            } else {
                result.removeAttribute(.paragraphStyle, range: paragraph)
            }
        }
    }

    /// Splits a string into paragraph ranges, each including its trailing line
    /// terminator, using the same line-break rules as the layout engine.
    private static func paragraphRanges(of string: String) -> [NSRange] {
        let ns = string as NSString
        var ranges: [NSRange] = []
        var index = 0
        while index < ns.length {
            var end = 0
            ns.getLineStart(nil, end: &end, contentsEnd: nil, for: NSRange(location: index, length: 0))
            ranges.append(NSRange(location: index, length: end - index))
            index = end
        }
        return ranges
    }

    /// Maps each new UTF-16 index to the old index it was retained from, or nil if
    /// it was inserted. Built from the stdlib `CollectionDifference` between the two
    /// code-unit arrays.
    private static func retainMap(old: [UInt16], new: [UInt16]) -> [Int?] {
        let diff = new.difference(from: old)
        var removedOld = Set<Int>()
        var insertedNew = Set<Int>()
        for change in diff {
            switch change {
            case .remove(let offset, _, _): removedOld.insert(offset)
            case .insert(let offset, _, _): insertedNew.insert(offset)
            }
        }

        var map = [Int?](repeating: nil, count: new.count)
        var oi = 0
        for j in 0..<new.count {
            if insertedNew.contains(j) { continue }
            while removedOld.contains(oi) { oi += 1 }
            map[j] = oi
            oi += 1
        }
        return map
    }
}
