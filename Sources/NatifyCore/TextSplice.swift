import Foundation

/// Pure text-splice math used by the AX "full value" replacement path. Kept
/// free of any Accessibility calls so it can be unit-tested directly — this is
/// the logic where a UTF-16 / emoji off-by-range bug would surface as a garbled
/// replacement ("weird symbol").
public enum TextSplice {
    /// Replaces `range` within `fullText` with `replacement`.
    ///
    /// `range` is interpreted in UTF-16 / `NSString` indices, matching what the
    /// Accessibility API returns for `kAXSelectedTextRangeAttribute`.
    ///
    /// - Returns: the new full string and the cursor location (UTF-16 offset)
    ///   immediately after the inserted text, or `nil` if `range` is negative or
    ///   extends past the end of `fullText`.
    public static func apply(fullText: String, range: CFRange,
                             replacement: String) -> (text: String, cursor: Int)? {
        let ns = fullText as NSString
        guard range.location >= 0, range.length >= 0,
              range.location + range.length <= ns.length else {
            return nil
        }

        let result = ns.replacingCharacters(
            in: NSRange(location: range.location, length: range.length),
            with: replacement
        )
        let cursor = range.location + (replacement as NSString).length
        return (result, cursor)
    }
}
