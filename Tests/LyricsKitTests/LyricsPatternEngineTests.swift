import Testing
import Foundation
@testable import LyricsCore

/// The legacy engine is the parsing LyricsCore did before the RegexBuilder
/// rewrite, kept for one release behind a hidden user-defaults key. These
/// tests check that the key selects it and that both engines parse every
/// input alike. Delete them with the legacy engine.
struct LyricsPatternEngineTests {
    // MARK: - Choosing the engine

    @Test func theRegexBuilderEngineIsTheDefault() throws {
        try withScratchUserDefaults { userDefaults in
            #expect(LyricsPatternEngine.resolve(from: userDefaults) == .regexBuilder)
        }
    }

    @Test func legacyInTheUserDefaultsSelectsTheLegacyEngine() throws {
        try withScratchUserDefaults { userDefaults in
            userDefaults.set("legacy", forKey: LyricsPatternEngine.userDefaultsKey)
            #expect(LyricsPatternEngine.resolve(from: userDefaults) == .legacy)

            userDefaults.set("regexBuilder", forKey: LyricsPatternEngine.userDefaultsKey)
            #expect(LyricsPatternEngine.resolve(from: userDefaults) == .regexBuilder)
        }
    }

    @Test func anUnknownUserDefaultsValueFallsBackToTheDefault() throws {
        try withScratchUserDefaults { userDefaults in
            for value: Any in ["Legacy", "nsRegularExpression", "", 1, true] {
                userDefaults.set(value, forKey: LyricsPatternEngine.userDefaultsKey)
                #expect(LyricsPatternEngine.resolve(from: userDefaults) == .regexBuilder, "\(value)")
            }
        }
    }

    @Test func aTestCanPinTheEngine() {
        LyricsPatternEngine.$override.withValue(.legacy) {
            #expect(LyricsPatternEngine.current == .legacy)
        }
        LyricsPatternEngine.$override.withValue(.regexBuilder) {
            #expect(LyricsPatternEngine.current == .regexBuilder)
        }
    }

    // MARK: - Both engines parse alike

    @Test func bothEnginesParseTheCorpusIdentically() {
        let documents = LyricsTextCorpus.edgeCases
            + LyricsTextCorpus.fixtures
            + LyricsTextCorpus.randomStrings(count: 5000, seed: 0x456E_6769_6E65_5374)
            + LyricsTextCorpus.randomDocuments(count: 5000, seed: 0x446F_6375_6D65_6E74)
        expectBothEnginesParseAlike(documents, requiringLyrics: true)
    }

    @Test(.enabled(if: !LyricsTextCorpus.lyricsLibrary.isEmpty, "no LyricsX lyrics library on this Mac"))
    func bothEnginesParseTheLyricsLibraryIdentically() {
        expectBothEnginesParseAlike(LyricsTextCorpus.lyricsLibrary, requiringLyrics: true)
    }

    // MARK: - Helpers

    private func expectBothEnginesParseAlike(
        _ documents: [String],
        requiringLyrics: Bool,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        var differingDocumentCount = 0
        var parsedDocumentCount = 0
        var examples: [String] = []
        for document in documents where !LyricsTextCorpus.containsTrappingTimeTag(document) {
            let legacyText = LyricsPatternEngine.$override.withValue(.legacy) { canonicalText(of: Lyrics(document)) }
            let currentText = LyricsPatternEngine.$override.withValue(.regexBuilder) { canonicalText(of: Lyrics(document)) }
            if legacyText != "nil" {
                parsedDocumentCount += 1
            }
            guard legacyText != currentText else {
                continue
            }
            differingDocumentCount += 1
            if examples.count < 3 {
                examples.append("document \(document.debugDescription.prefix(200))\nlegacy\n\(legacyText)\ncurrent\n\(currentText)")
            }
        }
        #expect(
            differingDocumentCount == 0,
            "\(differingDocumentCount) of \(documents.count) documents parse differently:\n\(examples.joined(separator: "\n\n"))",
            sourceLocation: sourceLocation
        )
        if requiringLyrics {
            #expect(parsedDocumentCount > 0, "no document parsed into lyrics", sourceLocation: sourceLocation)
        }
    }

    /// Everything `Lyrics(_:)` read, in an order that does not depend on
    /// dictionary iteration: ID tags and attachments sorted by key, positions
    /// written exactly, and the length the ID tags give.
    private func canonicalText(of lyrics: Lyrics?) -> String {
        guard let lyrics else {
            return "nil"
        }
        var lines = lyrics.idTags
            .sorted { $0.key.rawValue < $1.key.rawValue }
            .map { "id \($0.key.rawValue.debugDescription) \($0.value.debugDescription)" }
        lines.append("length \(lyrics.length.map { "\($0)" } ?? "nil")")
        for line in lyrics.lines {
            lines.append("line \(line.position) \(line.content.debugDescription)")
            for (tag, attachment) in line.attachments.content.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                lines.append("  [\(tag.rawValue)] \(attachment.description.debugDescription)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func withScratchUserDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suiteName = "LyricsPatternEngineTests.\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        try body(userDefaults)
    }
}
