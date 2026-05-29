import Foundation

/// Builds a short single-line preview of text for logging, with newlines
/// escaped to ⏎ and long strings truncated with an ellipsis.
public enum TextPreview {
    public static func format(_ text: String, limit: Int = 80) -> String {
        let oneLine = text.replacingOccurrences(of: "\n", with: "⏎")
        return oneLine.count > limit ? String(oneLine.prefix(limit)) + "…" : oneLine
    }
}
