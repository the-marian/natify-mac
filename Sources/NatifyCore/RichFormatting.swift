import AppKit

/// Decides whether a captured selection carries formatting worth preserving.
///
/// Plain text living in a rich field still has a base font attribute, but pasting
/// that back as RTF could change the target's styling for no reason. So we only
/// take the rich (RTF/HTML) write path when there is *meaningful* formatting —
/// a list, bold/italic, underline, strikethrough, or a link. Otherwise the
/// selection stays on the proven plain paths.
public enum RichFormatting {
    public static func hasMeaningful(_ string: NSAttributedString) -> Bool {
        let full = NSRange(location: 0, length: string.length)
        var found = false
        string.enumerateAttributes(in: full, options: []) { attrs, _, stop in
            if attrs[.link] != nil
                || (attrs[.underlineStyle] as? Int).map({ $0 != 0 }) == true
                || (attrs[.strikethroughStyle] as? Int).map({ $0 != 0 }) == true {
                found = true
                stop.pointee = true
                return
            }
            if let font = attrs[.font] as? NSFont {
                let traits = font.fontDescriptor.symbolicTraits
                if traits.contains(.bold) || traits.contains(.italic) {
                    found = true
                    stop.pointee = true
                    return
                }
            }
            if let paragraph = attrs[.paragraphStyle] as? NSParagraphStyle, !paragraph.textLists.isEmpty {
                found = true
                stop.pointee = true
            }
        }
        return found
    }
}
