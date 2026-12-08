import Testing
import Foundation
@testable import LyricsCore

/// Pins down what LyricsCore reads out of lyrics text, quirks included, so that
/// rewriting the patterns behind it cannot change a result unnoticed.
///
/// Every expectation here describes the parsing as it was before the patterns
/// were rewritten with RegexBuilder. A test that looks like it expects the wrong
/// thing (a fraction separator that can be any character, an attachment that
/// reaches only one of its time tags, a crash) is recording a known quirk: fix
/// the quirk on purpose and change the test with it.
///
/// Each test runs once per `LyricsPatternEngine`: the legacy engine is the old
/// parsing itself, kept for one release, and must keep passing too.
struct LyricsParsingCharacterizationTests {
    // MARK: - ID tags

    @Test(arguments: LyricsPatternEngine.allCases)
    func identifierTagsAreTrimmedAndEmptyValuesDropped(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [ti: Title ]
            [ ar :Artist]
            [al:]
            [by: ]
            [00:01.00]line
            """))

            #expect(lyrics.idTags == [.title: "Title", .artist: "Artist"])
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func aTimeTagIsNeverAnIdentifierTag(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [offset:500]
            [00:12]
            [-1:02.5]
            """))

            #expect(lyrics.idTags == [.offset: "500"])
            #expect(lyrics.lines.map(\.position) == [-57.5, 12])
            #expect(lyrics.lines.map(\.content) == ["", ""])
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func anIdentifierTagValueRunsToTheLastBracketOfItsLine(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [ti:a]b[c]
            [ar:x:y]
            [00:01]line
            """))

            #expect(lyrics.idTags[.title] == "a]b[c")
            #expect(lyrics.idTags[.artist] == "x:y")
        }
    }

    // MARK: - Lyrics lines

    @Test(arguments: LyricsPatternEngine.allCases)
    func aLineWithSeveralTimeTagsBecomesOneLinePerTag(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("[00:01.00][00:03.50]A"))

            #expect(lyrics.lines.map(\.position) == [1, 3.5])
            #expect(lyrics.lines.map(\.content) == ["A", "A"])
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func linesAreSortedByPosition(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [00:05]B
            [00:01]A
            [00:03]
            """))

            #expect(lyrics.lines.map(\.content) == ["A", "", "B"])
            #expect(lyrics.lines.map(\.position) == [1, 3, 5])
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func signedAndFractionalTimeTagsResolveToSeconds(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            #expect(resolveTimeTag("[01:02.5]") == [62.5])
            #expect(resolveTimeTag("[-1:30]") == [-30])
            #expect(resolveTimeTag("[+1:00]") == [60])
            #expect(resolveTimeTag("[1:2][3:04.25]") == [62, 184.25])
            #expect(resolveTimeTag("[1:2.]") == [])
            #expect(resolveTimeTag("[1.5:2]") == [])
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func aLineStartsOnlyAtTheBeginningOfALine(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [00:01]A [00:02]B
             [00:03]C
            """))

            #expect(lyrics.lines.map(\.content) == ["A [00:02]B"])
        }
    }

    // MARK: - Translations

    @Test(arguments: LyricsPatternEngine.allCases)
    func textInCornerBracketsBecomesTheTranslation(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("[00:01]Hello【你好】"))

            #expect(lyrics.lines.first?.content == "Hello")
            #expect(lyrics.lines.first?.attachments.translation() == "你好")
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func theTranslationRunsToTheLastClosingBracket(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [00:01]a【b】c【d】e
            [00:02]f【g
            """))

            #expect(lyrics.lines.map(\.content) == ["a", "f"])
            #expect(lyrics.lines[0].attachments.translation() == "b】c【d")
            #expect(lyrics.lines[1].attachments.translation() == nil)
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func anEmptyTranslationIsNotKept(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("[00:01]Hello【】"))

            #expect(lyrics.lines.first?.content == "Hello")
            #expect(lyrics.lines.first?.attachments.translation() == nil)
        }
    }

    // MARK: - Attachment lines

    @Test(arguments: LyricsPatternEngine.allCases)
    func aLineWhoseTimeTagsAreFollowedByABracketIsNotALyricsLine(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [00:01][tr]译文
            [00:01]A
            """))

            #expect(lyrics.lines.map(\.content) == ["A"])
            #expect(Lyrics("[00:01][00:02][tr]x") == nil)
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func anAttachmentLineAppliesToItsLastTimeTagOnly(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [00:01]A
            [00:02]B
            [00:01][00:02][tr]译文
            """))

            #expect(lyrics.lines.map { $0.attachments.translation() } == [nil, "译文"])
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func anAttachmentReachesOnlyALineAtExactlyItsPosition(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [00:01]A
            [00:01.5][tr]x
            [00:03][tr]y
            """))

            #expect(lyrics.lines.first?.attachments.translation() == nil)
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func anAttachmentTagEndsAtTheFirstClosingBracket(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [00:01]A
            [00:01][tr:zh-Hans]译]文
            """))

            #expect(lyrics.lines.first?.attachments[.translation(languageCode: "zh-Hans")] == "译]文")
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func inlineTimeTagAttachmentsParseIntoTags(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [00:12.000]abc
            [00:12.000][tt]<0,0><500,2><1000>
            """))

            let inlineTimeTag = try #require(lyrics.lines.first?.attachments.timetag)
            #expect(inlineTimeTag.tags.map(\.index) == [0, 2])
            #expect(inlineTimeTag.tags.map(\.timeMSec) == [0, 500])
            #expect(inlineTimeTag.durationMSec == 1000)
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func furiganaAttachmentsParseIntoRanges(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("""
            [00:01]漢字です
            [00:01][fu]<かん,0,1><じ,1,2>
            """))

            let furigana = try #require(lyrics.lines.first?.attachments.furigana)
            #expect(furigana.attributes.map(\.content) == ["かん", "じ"])
            #expect(furigana.attributes.map(\.range) == [0 ..< 1, 1 ..< 2])
        }
    }

    // MARK: - Line endings and empty documents

    @Test(arguments: LyricsPatternEngine.allCases)
    func carriageReturnAndCRLFLineEndingsParseLikeLineFeeds(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lineFeedLyrics = try #require(Lyrics("[ti:T]\n[00:01]A【a】\n[00:02]B\n[00:03]C\n[00:01][tr:x]y"))
            let mixedLyrics = try #require(Lyrics("[ti:T]\r\n[00:01]A【a】\r\n[00:02]B\r[00:03]C\r\n[00:01][tr:x]y\r\n"))

            for lyrics in [lineFeedLyrics, mixedLyrics] {
                #expect(lyrics.idTags == [.title: "T"])
                #expect(lyrics.lines.map(\.content) == ["A", "B", "C"])
                #expect(lyrics.lines.map(\.position) == [1, 2, 3])
                #expect(lyrics.lines.first?.attachments.translation() == "a")
                #expect(lyrics.lines.first?.attachments[.translation(languageCode: "x")] == "y")
            }
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func otherLineSeparatorsStayInsideTheContent(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let lyrics = try #require(Lyrics("[00:01]A\u{2028}[00:02]B"))

            #expect(lyrics.lines.map(\.content) == ["A\u{2028}[00:02]B"])
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func aDocumentWithoutTimedLinesIsNil(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            #expect(Lyrics("") == nil)
            #expect(Lyrics("[ti:x]\nplain text") == nil)
            #expect(Lyrics("text [00:01]") == nil)
        }
    }

    // MARK: - Length

    @Test(arguments: LyricsPatternEngine.allCases)
    func lengthReadsMinutesAndSecondsOrSecondsAlone(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            #expect(length(of: "3:25") == 205)
            #expect(length(of: "125.5") == 125.5)
            #expect(length(of: " 3:25\t") == 205)
            #expect(length(of: "3:25\n") == 205)
            #expect(length(of: "abc") == nil)
            #expect(length(of: "3:") == nil)
            #expect(length(of: nil) == nil)
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func lengthTreatsAnyCharacterAsTheFractionSeparator(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            #expect(length(of: "1x5") == 0)
            #expect(length(of: "1:2:3") == 60)
        }
    }

    // MARK: - Inline time tags and range attributes

    @Test(arguments: LyricsPatternEngine.allCases)
    func inlineTimeTagReadsTagsAndDuration(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let inlineTimeTag = try #require(LyricsLine.Attachments.InlineTimeTag("<0,0><500,2><1000><2000>"))

            #expect(inlineTimeTag.tags.map(\.index) == [0, 2])
            #expect(inlineTimeTag.tags.map(\.timeMSec) == [0, 500])
            #expect(inlineTimeTag.durationMSec == 1000)
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func inlineTimeTagNeedsAtLeastOneTag(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            #expect(LyricsLine.Attachments.InlineTimeTag("<1000>") == nil)
            #expect(LyricsLine.Attachments.InlineTimeTag("<a,1>") == nil)

            let withoutDuration = try #require(LyricsLine.Attachments.InlineTimeTag("x<100,1>y"))
            #expect(withoutDuration.tags.map(\.timeMSec) == [100])
            #expect(withoutDuration.durationMSec == nil)
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func rangeAttributeReadsContentAndBounds(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let rangeAttribute = try #require(LyricsLine.Attachments.RangeAttribute("<漢字,0,2><か,3,4>"))

            #expect(rangeAttribute.attributes.map(\.content) == ["漢字", "か"])
            #expect(rangeAttribute.attributes.map(\.range) == [0 ..< 2, 3 ..< 4])
        }
    }

    @Test(arguments: LyricsPatternEngine.allCases)
    func rangeAttributeContentRunsToItsFirstComma(engine: LyricsPatternEngine) throws {
        try parse(with: engine) {
            let rangeAttribute = try #require(LyricsLine.Attachments.RangeAttribute("<a<b,1,3>"))

            #expect(rangeAttribute.attributes.map(\.content) == ["a<b"])
            #expect(LyricsLine.Attachments.RangeAttribute("<x,3,1>") == nil)
            #expect(LyricsLine.Attachments.RangeAttribute("<,1,2>") == nil)
        }
    }

    // MARK: - Known issue

    /// A full-width digit is a decimal digit to the patterns but not to
    /// `Double(_:)`, so `resolveTimeTag(_:)` force-unwraps `nil`. Kept as it
    /// was; fixing it is a change of behavior of its own.
    @Test func fullWidthDigitTimeTagsStillCrash() async {
        await #expect(processExitsWith: .failure) {
            LyricsPatternEngine.$override.withValue(.regexBuilder) {
                _ = Lyrics("[１:00]x")
            }
        }
        await #expect(processExitsWith: .failure) {
            LyricsPatternEngine.$override.withValue(.legacy) {
                _ = Lyrics("[１:00]x")
            }
        }
    }

    // MARK: - Helpers

    /// Runs `body` with `engine` reading the text, so that every expectation
    /// holds for the RegexBuilder patterns and for the ones they replaced.
    private func parse(with engine: LyricsPatternEngine, _ body: () throws -> Void) throws {
        try LyricsPatternEngine.$override.withValue(engine, operation: body)
    }

    private func length(of lengthTag: String?) -> TimeInterval? {
        let lyrics = Lyrics(lines: [], idTags: [:])
        lyrics.idTags[.length] = lengthTag
        return lyrics.length
    }
}
