import Testing
import Foundation
@testable import NatifyCore

@Suite("RewriteStyle")
struct RewriteStyleTests {
    /// A scratch UserDefaults so these tests never touch `.standard` (which the
    /// serialized APIService suite reads while running in parallel with us).
    private func scratchDefaults() -> UserDefaults {
        let name = "RewriteStyleTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("Unset style defaults to polish (the pre-styles behavior)")
    func defaultsToPolish() {
        #expect(RewriteStyle.current(from: scratchDefaults()) == .polish)
    }

    @Test("A stored style raw value is read back")
    func storedStyleIsRead() {
        let defaults = scratchDefaults()
        defaults.set("professional", forKey: RewriteStyle.defaultsKey)
        #expect(RewriteStyle.current(from: defaults) == .professional)
    }

    @Test("An unrecognized stored value falls back to polish")
    func unknownStyleFallsBack() {
        let defaults = scratchDefaults()
        defaults.set("shakespearean", forKey: RewriteStyle.defaultsKey)
        #expect(RewriteStyle.current(from: defaults) == .polish)
    }

    @Test("Polish keeps the legacy prompt key; other styles get their own")
    func promptKeysAreDistinct() {
        #expect(RewriteStyle.polish.promptKey == "prompt")
        let keys = RewriteStyle.allCases.map(\.promptKey)
        #expect(Set(keys).count == keys.count)
    }

    @Test("activePrompt is the default until a customization is stored")
    func activePromptPrefersOverride() {
        let defaults = scratchDefaults()
        let style = RewriteStyle.natify

        #expect(style.activePrompt(from: defaults) == style.defaultPrompt)

        defaults.set("custom instructions", forKey: style.promptKey)
        #expect(style.activePrompt(from: defaults) == "custom instructions")
    }

    @Test("Customizing one style leaves the others on their defaults")
    func overridesAreIndependent() {
        let defaults = scratchDefaults()
        defaults.set("custom polish", forKey: RewriteStyle.polish.promptKey)

        #expect(RewriteStyle.natify.activePrompt(from: defaults) == RewriteStyle.natify.defaultPrompt)
        #expect(RewriteStyle.professional.activePrompt(from: defaults) == RewriteStyle.professional.defaultPrompt)
    }

    @Test("Every style's prompt is distinct and carries the shared rules")
    func defaultPromptsShareTheCriticalRules() {
        let prompts = RewriteStyle.allCases.map(\.defaultPrompt)
        #expect(Set(prompts).count == prompts.count)

        for prompt in prompts {
            #expect(prompt.contains("YOU NEVER REFUSE"))
            #expect(prompt.contains("OUTPUT COMPOSITION (critical)"))
            #expect(prompt.contains("Preserve the original formatting EXACTLY"))
        }
    }
}
