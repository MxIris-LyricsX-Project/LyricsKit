import Foundation

/// Which patterns LyricsCore reads lyrics text with.
///
/// The RegexBuilder patterns are the default. The NSRegularExpression patterns
/// they replaced stay for one release, in case the rewrite misreads some
/// lyrics, and a hidden user-defaults key selects them:
///
///     defaults write com.JH.LyricsX LyricsKitPatternEngine legacy
///
/// The key is read the first time lyrics are parsed, so a change takes a
/// relaunch. Remove this type with LegacyRegexPattern.swift.
enum LyricsPatternEngine: String, CaseIterable, Sendable {
    /// The RegexBuilder patterns in RegexPattern.swift.
    case regexBuilder
    /// The NSRegularExpression patterns in LegacyRegexPattern.swift.
    case legacy

    static let userDefaultsKey = "LyricsKitPatternEngine"
    static let `default`: LyricsPatternEngine = .regexBuilder

    /// The engine the standard user defaults select, read once.
    static let preferred = resolve(from: .standard)

    /// Pins the engine for the code a test runs, leaving the process-wide
    /// choice and every other test alone.
    @TaskLocal static var override: LyricsPatternEngine?

    /// The engine parsing uses right now.
    static var current: LyricsPatternEngine {
        override ?? preferred
    }

    /// The engine `userDefaults` selects; anything but a known raw value
    /// selects the default.
    static func resolve(from userDefaults: UserDefaults) -> LyricsPatternEngine {
        guard let rawValue = userDefaults.string(forKey: userDefaultsKey),
              let engine = LyricsPatternEngine(rawValue: rawValue) else {
            return .default
        }
        return engine
    }
}
