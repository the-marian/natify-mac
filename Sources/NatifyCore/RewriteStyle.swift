import Foundation

/// The three rewrite approaches the user can pick from. The selection is sent to
/// the backend, which owns the system prompt for each style; the app only stores
/// and displays the choice.
enum RewriteStyle: String, CaseIterable, Identifiable {
    /// Least intrusive: fix clear errors only, keep everything else verbatim.
    case polish
    /// Rephrase the text the way a fluent native speaker would say it.
    case natify
    /// Most correct grammar, punctuation, and a polished professional register.
    case professional

    static let defaultsKey = "rewriteStyle"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .polish: return "Polish"
        case .natify: return "Natify"
        case .professional: return "Professional"
        }
    }

    /// One-line description shown under the style picker in Settings.
    var summary: String {
        switch self {
        case .polish:
            return "Fixes clear errors only — the least intrusive rewrite."
        case .natify:
            return "Rephrases the text the way a native speaker would say it."
        case .professional:
            return "Most correct grammar, formatting, and a professional style."
        }
    }

    /// A short messy sample shown once above the onboarding style picker, so the
    /// `exampleAfter` of each style can be read as a before → after pair.
    static let exampleBefore = "i think we should of met yesterday but i couldnt make it"

    /// What `exampleBefore` becomes under this style — concretely illustrates how
    /// intrusive each option is (capitalization and punctuation especially).
    var exampleAfter: String {
        switch self {
        case .polish:
            // Fixes only the clear errors; keeps the lowercase start and adds no
            // closing punctuation.
            return "i think we should have met yesterday but i couldn't make it"
        case .natify:
            // Natural phrasing with full punctuation: capitalized, comma, period.
            return "I think we should've met yesterday, but I couldn't make it."
        case .professional:
            return "I believe we were meant to meet yesterday, but I was unable to make it."
        }
    }

    /// The default style for a user who hasn't chosen one yet (onboarding
    /// pre-selects it). Natify is the recommended, most generally useful option.
    static let fallback = RewriteStyle.natify

    /// The selected style; unset or unrecognized values fall back to `fallback`.
    static func current(from defaults: UserDefaults = .standard) -> RewriteStyle {
        defaults.string(forKey: defaultsKey).flatMap(RewriteStyle.init) ?? fallback
    }
}
