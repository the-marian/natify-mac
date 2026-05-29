import Testing
@testable import NatifyCore

@Suite("WriteStrategy")
struct WriteStrategyTests {
    // Regression guard: Chromium/Electron apps (Claude, Slack, VS Code, …) accept
    // an AX write and return .success but never apply it, so a successful AX *read*
    // must NOT route the write through the native AX path. The write has to use
    // paste instead, otherwise the replacement silently no-ops on screen.
    @Test("Chromium uses paste even when an AX element was read")
    func chromiumWithReadableElementStillPastes() {
        #expect(WriteStrategy.choose(hasUsableAXElement: true, isChromium: true) == .paste)
    }

    @Test("Non-Chromium app with a usable element uses the native AX write")
    func nativeAppUsesAX() {
        #expect(WriteStrategy.choose(hasUsableAXElement: true, isChromium: false) == .nativeAX)
    }

    @Test("No usable AX element always falls back to paste")
    func noElementPastes() {
        // True for both kinds of app: if AX gave us nothing to write to (e.g. the
        // selection came from the ⌘C clipboard fallback), paste is the only path.
        #expect(WriteStrategy.choose(hasUsableAXElement: false, isChromium: false) == .paste)
        #expect(WriteStrategy.choose(hasUsableAXElement: false, isChromium: true) == .paste)
    }
}
