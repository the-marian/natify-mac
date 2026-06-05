import AppKit

/// Decides what text to send the LLM and whether to preserve formatting, given a
/// selection captured off the clipboard.
///
/// Two independent decisions, often conflated:
///
///  * **What plain text the LLM sees.** When an attributed flavour was captured, its
///    text is *always* the canonical input — `readAttributedString` already ran it
///    through `RichText.normalizedForEditing`, stripping the literal list markers
///    Apple Notes bakes into a copied line (`"\t•\t\t3.\t…"`). The raw pasteboard
///    `.string` still carries those markers; sending them to the LLM and pasting them
///    back doubles them on top of the list's own auto-marker (the "3. • 3."
///    corruption). Falls back to the raw plain string only when no attributed flavour
///    was offered.
///
///  * **Whether to keep formatting on write-back.** Only when the selection carried
///    *meaningful* formatting (`RichFormatting.hasMeaningful`). Pasting RTF for
///    otherwise-plain text would needlessly restyle it, so plain text keeps the proven
///    plain write paths even though its (clean) attributed text is still used as input.
///
/// The crucial case the split fixes: a single Notes list item has its marker as
/// literal text with *no* real `NSTextList`, so `hasMeaningful` is false — yet its
/// text must still be the marker-stripped version. Gating the input on
/// `hasMeaningful` (the old behaviour) discarded the clean text and reintroduced the
/// corruption for exactly the lists this whole pipeline exists to protect.
enum SelectionInput {
    /// The text to send to the LLM, plus the attributed string to re-apply on
    /// write-back (nil when there's no formatting worth preserving).
    struct Resolved {
        let plain: String
        let attributedToPreserve: NSAttributedString?
    }

    static func resolve(rawPlain: String, attributed: NSAttributedString?) -> Resolved {
        guard let attributed else {
            return Resolved(plain: rawPlain, attributedToPreserve: nil)
        }
        return Resolved(plain: attributed.string,
                        attributedToPreserve: RichFormatting.hasMeaningful(attributed) ? attributed : nil)
    }
}
