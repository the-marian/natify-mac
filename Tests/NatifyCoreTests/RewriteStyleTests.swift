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

    @Test("Unset style defaults to the recommended fallback (natify)")
    func defaultsToFallback() {
        #expect(RewriteStyle.fallback == .natify)
        #expect(RewriteStyle.current(from: scratchDefaults()) == .natify)
    }

    @Test("A stored style raw value is read back")
    func storedStyleIsRead() {
        let defaults = scratchDefaults()
        defaults.set("professional", forKey: RewriteStyle.defaultsKey)
        #expect(RewriteStyle.current(from: defaults) == .professional)
    }

    @Test("An unrecognized stored value falls back to the default")
    func unknownStyleFallsBack() {
        let defaults = scratchDefaults()
        defaults.set("shakespearean", forKey: RewriteStyle.defaultsKey)
        #expect(RewriteStyle.current(from: defaults) == RewriteStyle.fallback)
    }

    @Test("Every style has a distinct, stable raw value sent to the backend")
    func rawValuesAreDistinctAndStable() {
        let raws = RewriteStyle.allCases.map(\.rawValue)
        #expect(Set(raws).count == raws.count)
        #expect(RewriteStyle.polish.rawValue == "polish")
        #expect(RewriteStyle.natify.rawValue == "natify")
        #expect(RewriteStyle.professional.rawValue == "professional")
    }
}
