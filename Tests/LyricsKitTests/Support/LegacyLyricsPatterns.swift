import Foundation
@testable import LyricsCore

/// One match of a pattern, as UTF-16 ranges: the whole match first, then each
/// capture group, `nil` where a group did not take part in the match.
///
/// Comparing ranges rather than matched text also catches a match that finds
/// the same characters somewhere else.
struct PatternMatchRecord: Equatable, CustomStringConvertible {
    var groupRanges: [Range<Int>?]

    var description: String {
        groupRanges.map { range in
            range.map { "\($0.lowerBound)..<\($0.upperBound)" } ?? "nil"
        }.joined(separator: " ")
    }
}

/// The eight patterns LyricsCore reads lyrics text with.
///
/// Each case pairs the RegexBuilder pattern LyricsCore uses now with the
/// NSRegularExpression pattern it replaced, copied here verbatim with its
/// options. This copy is the reference the rewrite is held to, and it stays
/// when LyricsCore's own legacy copy (LegacyRegexPattern.swift) is deleted.
enum LyricsPattern: String, CaseIterable, Sendable {
    case timeTag
    case id3Tag
    case lyricsLine
    case base60Time
    case lyricsLineAttachment
    case timeLineAttachment
    case timeLineAttachmentDuration
    case rangeAttachment

    /// The pattern before the RegexBuilder rewrite, and its options.
    var legacyPattern: (pattern: String, options: NSRegularExpression.Options) {
        switch self {
        case .timeTag:
            return (#"\[([-+]?\d+):(\d+(?:\.\d+)?)\]"#, [])
        case .id3Tag:
            return (#"^(?!\[[+-]?\d+:\d+(?:\.\d+)?\])\[(.+?):(.+)\]$"#, .anchorsMatchLines)
        case .lyricsLine:
            return (#"^((?:\[[+-]?\d+:\d+(?:\.\d+)?\])+)(?!\[)([^【\n\r]*)(?:【(.*)】)?"#, .anchorsMatchLines)
        case .base60Time:
            return (#"^\s*(?:(\d+):)?(\d+(?:.\d+)?)\s*$"#, [])
        case .lyricsLineAttachment:
            return (#"^(\[[+-]?\d+:\d+(?:\.\d+)?\])+\[(.+?)\](.*)"#, .anchorsMatchLines)
        case .timeLineAttachment:
            return (#"<(\d+,\d+)>"#, [])
        case .timeLineAttachmentDuration:
            return (#"<(\d+)>"#, [])
        case .rangeAttachment:
            return (#"<([^,]+,\d+,\d+)>"#, [])
        }
    }

    /// Every match the pre-rewrite pattern finds in `text`.
    func legacyRecords(in text: String) -> [PatternMatchRecord] {
        let expression = Self.legacyExpressions[self]!
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        return expression.matches(in: text, range: fullRange).map { match in
            PatternMatchRecord(groupRanges: (0 ..< match.numberOfRanges).map { groupIndex in
                let range = match.range(at: groupIndex)
                guard range.location != NSNotFound else {
                    return nil
                }
                return range.location ..< range.location + range.length
            })
        }
    }

    /// Every match LyricsCore's RegexBuilder pattern finds in `text`.
    func currentRecords(in text: String) -> [PatternMatchRecord] {
        let regex = Self.currentRegexes[self]!
        return text.matches(of: regex).map { match in
            PatternMatchRecord(groupRanges: match.output.map { group in
                group.range.map { range in
                    range.lowerBound.utf16Offset(in: text) ..< range.upperBound.utf16Offset(in: text)
                }
            })
        }
    }

    private static let legacyExpressions: [LyricsPattern: NSRegularExpression] = Dictionary(
        uniqueKeysWithValues: allCases.map { pattern in
            let (source, options) = pattern.legacyPattern
            // The sources are literals that compiled for years; a failure here is a typo in this file.
            return (pattern, try! NSRegularExpression(pattern: source, options: options))
        }
    )

    private static let currentRegexes: [LyricsPattern: Regex<AnyRegexOutput>] = [
        .timeTag: Regex(timeTagRegex),
        .id3Tag: Regex(id3TagRegex),
        .lyricsLine: Regex(lyricsLineRegex),
        .base60Time: Regex(base60TimeRegex),
        .lyricsLineAttachment: Regex(lyricsLineAttachmentRegex),
        .timeLineAttachment: Regex(timeLineAttachmentRegex),
        .timeLineAttachmentDuration: Regex(timeLineAttachmentDurationRegex),
        .rangeAttachment: Regex(rangeAttachmentRegex),
    ]
}
