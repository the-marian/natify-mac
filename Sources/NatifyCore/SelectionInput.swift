import AppKit

/// Decides what text to send the LLM and whether to preserve formatting, given a
/// selection captured off the clipboard.
///
/// Two independent decisions, often conflated:
///
///  * **Whether to keep formatting on write-back.** Only when the selection carried
///    *meaningful* formatting (`RichFormatting.hasMeaningful`: list, bold/italic,
///    underline, strikethrough, link). Pasting RTF for otherwise-plain text would
///    needlessly restyle it, so plain text keeps the proven plain write paths.
///
///  * **What plain text the LLM sees.** Three cases:
///    - Formatting is being preserved → use the attributed string's text, so the
///      write-back attribute transfer (which diffs against `attributed.string`) lines
///      up with what the LLM edited.
///    - No formatting, but the raw text carries the literal tab-delimited list markers
///      Apple Notes bakes into a copied single item (`"\t•\t\t3.\t…"`) → use the
///      *normalized* attributed text, which `RichText.normalizedForEditing` already
///      stripped of those markers. Sending them to the LLM and pasting them back
///      doubles them on top of the list's own auto-marker (the "3. • 3." corruption);
///      that case is a single line, so there are no blank lines to lose.
///    - No formatting, ordinary text → use the **raw** pasteboard plain string, so its
///      exact whitespace survives. The HTML→attributed round-trip an Electron/web
///      editor's clipboard goes through collapses empty paragraphs, silently dropping
///      the blank lines between paragraphs; the raw string keeps them intact.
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
        if RichFormatting.hasMeaningful(attributed) {
            return Resolved(plain: attributed.string, attributedToPreserve: attributed)
        }
        if RichText.hasLiteralMarkers(in: rawPlain) {
            return Resolved(plain: attributed.string, attributedToPreserve: nil)
        }
        return Resolved(plain: rawPlain, attributedToPreserve: nil)
    }
}
