import Testing
@testable import NatifyCore

@Suite("RefusalDetector")
struct RefusalDetectorTests {
    @Test("Common refusal openers are detected", arguments: [
        "I'm sorry, but I can't comply with that.",
        "I am sorry, I won't do that.",
        "I can't help with this request.",
        "I cannot assist with that.",
        "I can not do that.",
        "I'm unable to rewrite this.",
        "I am unable to help.",
        "As an AI, I must decline.",
    ])
    func detectsRefusals(_ text: String) {
        #expect(RefusalDetector.looksLikeRefusal(text))
    }

    @Test("Matching is case-insensitive and ignores surrounding whitespace")
    func trimsAndLowercases() {
        #expect(RefusalDetector.looksLikeRefusal("\n  I'M SORRY, no.\n"))
    }

    @Test("Typographic apostrophes (U+2019) are matched like straight ones", arguments: [
        "I\u{2019}m sorry, but I can\u{2019}t help with that.",
        "I can\u{2019}t do that.",
        "I\u{2019}m unable to comply.",
    ])
    func detectsCurlyApostropheRefusals(_ text: String) {
        #expect(RefusalDetector.looksLikeRefusal(text))
    }

    @Test("A normal rewrite is not a refusal", arguments: [
        "Here is the rewritten text.",
        "The meeting is scheduled for Tuesday.",
        "Sorry I'm late — let's begin.", // marker mid-string, not a prefix
        "",
    ])
    func acceptsNonRefusals(_ text: String) {
        #expect(!RefusalDetector.looksLikeRefusal(text))
    }
}
