import Testing
import Foundation
@testable import LyricsService

struct AppleMusicProviderLanguageTests {
    @Test(arguments: [
        "zh-Hans-CN",
        "zh-Hans-HK",
        "zh-Hant-TW",
        "zh-Hans",
        "es-419",
        "yue-Hant-HK",
        "sr-Latn-RS",
        "en-US",
        "ja-JP",
        "en",
    ])
    func preferredLanguagePreservesFullBCP47Tag(languageTag: String) {
        let resolved = LyricsProviders.AppleMusic.resolveLanguage(
            override: nil,
            preferredLanguages: [languageTag, "en-US"]
        )
        #expect(resolved == languageTag)
    }

    @Test func explicitOverrideTakesPrecedenceAndTrimsWhitespace() {
        let resolved = LyricsProviders.AppleMusic.resolveLanguage(
            override: "  zh-Hant-TW  ",
            preferredLanguages: ["en-US"]
        )
        #expect(resolved == "zh-Hant-TW")
    }

    @Test(arguments: [nil, "", "   "] as [String?])
    func emptyOrWhitespaceOverrideFallsThroughToPreferredLanguages(override: String?) {
        let resolved = LyricsProviders.AppleMusic.resolveLanguage(
            override: override,
            preferredLanguages: ["zh-Hans-CN"]
        )
        #expect(resolved == "zh-Hans-CN")
    }

    @Test func emptyPreferredLanguagesFallsBackToSimplifiedChinese() {
        let resolved = LyricsProviders.AppleMusic.resolveLanguage(
            override: nil,
            preferredLanguages: []
        )
        #expect(resolved == "zh-Hans")
    }
}
