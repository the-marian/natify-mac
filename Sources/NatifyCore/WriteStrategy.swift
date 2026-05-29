import Foundation

/// Decides how a natified result is written back into the focused field.
///
/// The subtlety this encodes: Chromium/Electron apps (Claude, Slack, VS Code, …)
/// expose a readable AX tree but their AX *write* is a lie. Setting
/// `kAXSelectedTextAttribute` returns `kAXErrorSuccess` yet never reaches the DOM,
/// so the text appears replaced in our logs while nothing changes on screen. Such
/// apps must therefore go through the synthetic-paste path even when the AX read
/// succeeded. A non-Chromium app that gave us a usable element can use the native
/// AX write.
public enum WriteStrategy: Equatable {
    /// Set `kAXSelectedTextAttribute` on the focused element (with the full-value
    /// splice as its own internal fallback).
    case nativeAX
    /// Synthesise ⌘V from the clipboard. Used when no usable AX element was read,
    /// or for Chromium/Electron apps whose AX write is silently dropped.
    case paste

    /// - Parameters:
    ///   - hasUsableAXElement: a focused AX element yielded a non-empty selection
    ///     and is available to write to.
    ///   - isChromium: the app accepted the `AXManualAccessibility` attribute,
    ///     which identifies it as Chromium/Electron.
    public static func choose(hasUsableAXElement: Bool, isChromium: Bool) -> WriteStrategy {
        guard hasUsableAXElement, !isChromium else { return .paste }
        return .nativeAX
    }
}
