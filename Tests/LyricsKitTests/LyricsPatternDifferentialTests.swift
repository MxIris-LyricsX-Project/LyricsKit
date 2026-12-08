import Testing
import Foundation
@testable import LyricsCore

/// Holds each of LyricsCore's RegexBuilder patterns to the NSRegularExpression
/// pattern it replaced: on every input, the same matches at the same places,
/// with every capture group the same, or absent in both.
///
/// The patterns match one Unicode scalar at a time to get there. Switched to
/// Swift's default, whole characters, `lyricsLine` and `base60Time` already
/// differ on the edge cases ("\r\n", a combining mark after a digit).
struct LyricsPatternDifferentialTests {
    @Test(arguments: LyricsPattern.allCases)
    func eachPatternMatchesItsPredecessorOnEdgeCases(pattern: LyricsPattern) {
        expectSameMatches(of: pattern, over: LyricsTextCorpus.edgeCases, requiringMatches: true)
    }

    @Test(arguments: LyricsPattern.allCases)
    func eachPatternMatchesItsPredecessorOnFixtures(pattern: LyricsPattern) {
        #expect(!LyricsTextCorpus.fixtures.isEmpty)
        expectSameMatches(of: pattern, over: LyricsTextCorpus.fixtures, requiringMatches: false)
    }

    @Test(arguments: LyricsPattern.allCases)
    func eachPatternMatchesItsPredecessorOnSeededRandomInput(pattern: LyricsPattern) {
        let inputs = LyricsTextCorpus.randomStrings(count: 20000, seed: 0x4C79_7269_6373_584B)
        expectSameMatches(of: pattern, over: inputs, requiringMatches: true)
    }

    @Test(.enabled(if: !LyricsTextCorpus.lyricsLibrary.isEmpty, "no LyricsX lyrics library on this Mac"),
          arguments: LyricsPattern.allCases)
    func eachPatternMatchesItsPredecessorOnTheLyricsLibrary(pattern: LyricsPattern) {
        expectSameMatches(of: pattern, over: LyricsTextCorpus.lyricsLibrary, requiringMatches: false)
    }

    // MARK: - Helpers

    private func expectSameMatches(
        of pattern: LyricsPattern,
        over inputs: [String],
        requiringMatches: Bool,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        var differingInputCount = 0
        var examples: [String] = []
        var legacyMatchCount = 0
        for input in inputs {
            let legacyRecords = pattern.legacyRecords(in: input)
            let currentRecords = pattern.currentRecords(in: input)
            legacyMatchCount += legacyRecords.count
            guard legacyRecords != currentRecords else {
                continue
            }
            differingInputCount += 1
            if examples.count < 6 {
                examples.append("""
                input   \(escaped(input))
                legacy  \(legacyRecords.prefix(3))
                current \(currentRecords.prefix(3))
                """)
            }
        }
        #expect(
            differingInputCount == 0,
            "\(differingInputCount) of \(inputs.count) inputs match differently:\n\(examples.joined(separator: "\n"))",
            sourceLocation: sourceLocation
        )
        if requiringMatches {
            #expect(legacyMatchCount > 0, "the inputs never exercise \(pattern)", sourceLocation: sourceLocation)
        }
    }

    private func escaped(_ input: String) -> String {
        let shortened = input.count > 160 ? String(input.prefix(160)) + "…" : input
        return shortened.unicodeScalars.map { scalar in
            (0x20 ..< 0x7F).contains(scalar.value) ? String(scalar) : "\\u{\(String(scalar.value, radix: 16))}"
        }.joined()
    }
}
