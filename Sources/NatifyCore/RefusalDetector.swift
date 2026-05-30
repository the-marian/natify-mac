import Foundation

/// Detects when an LLM returned a refusal instead of a rewrite.
///
/// The model occasionally declines to rewrite a selection (e.g. it reads the
/// text as an instruction it won't follow) and answers with "I'm sorry, but I
/// can't…". Pasting that boilerplate over the user's text would be worse than
/// doing nothing, so we detect it, retry once, and otherwise keep the original.
public enum RefusalDetector {
    /// Common openers a refusal clusters around. Matched as a prefix on the
    /// trimmed, lowercased output.
    private static let markers = [
        "i'm sorry", "i am sorry",
        "i can't", "i cannot", "i can not",
        "i'm unable", "i am unable",
        "as an ai",
    ]

    public static func looksLikeRefusal(_ output: String) -> Bool {
        // LLMs frequently emit a typographic apostrophe (U+2019 ’) where the
        // markers use a straight ASCII one ('). Normalise so "I’m"/"can’t" match.
        let lowered = output
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return markers.contains { lowered.hasPrefix($0) }
    }
}
