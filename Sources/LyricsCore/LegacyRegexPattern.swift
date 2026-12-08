import Foundation
import Regex

// The NSRegularExpression patterns LyricsCore read lyrics text with before
// RegexPattern.swift rewrote them with RegexBuilder, and the way their
// captures were taken apart, kept verbatim for one release. They answer only
// when LyricsPatternEngine.current is `.legacy`, which a user selects with
//
//     defaults write com.JH.LyricsX LyricsKitPatternEngine legacy
//
// Once a release has shipped the rewrite without reports of misread lyrics,
// delete this file, LyricsPatternEngine, the `.legacy` branches of
// LyricsPatternMatching, LyricsPatternEngineTests, and LyricsCore's dependency
// on the `Regex` package. LyricsX's Documentations/Internal/LyricsTextPatterns.md
// lists the documentation that goes with them.

// swiftlint:disable force_try
private let legacyTimeTagRegex = Regex(#"\[([-+]?\d+):(\d+(?:\.\d+)?)\]"#)

private let legacyID3TagRegex = try! Regex(#"^(?!\[[+-]?\d+:\d+(?:\.\d+)?\])\[(.+?):(.+)\]$"#, options: .anchorsMatchLines)

private let legacyLyricsLineRegex = try! Regex(#"^((?:\[[+-]?\d+:\d+(?:\.\d+)?\])+)(?!\[)([^【\n\r]*)(?:【(.*)】)?"#, options: .anchorsMatchLines)

private let legacyBase60TimeRegex = Regex(#"^\s*(?:(\d+):)?(\d+(?:.\d+)?)\s*$"#)

private let legacyLyricsLineAttachmentRegex = try! Regex(#"^(\[[+-]?\d+:\d+(?:\.\d+)?\])+\[(.+?)\](.*)"#, options: .anchorsMatchLines)

private let legacyTimeLineAttachmentRegex = Regex(#"<(\d+,\d+)>"#)

private let legacyTimeLineAttachmentDurationRegex = Regex(#"<(\d+)>"#)

private let legacyRangeAttachmentRegex = Regex(#"<([^,]+,\d+,\d+)>"#)
// swiftlint:enable force_try

/// `LyricsPatternMatching`'s answers from the patterns above, taking each
/// capture the way the code that used them did.
enum LegacyLyricsPatternMatching {
    static func identifierTags(in text: String) -> [(key: Substring, value: Substring)] {
        legacyID3TagRegex.matches(in: text).compactMap { match in
            guard let key = match[1]?.content, let value = match[2]?.content else {
                return nil
            }
            return (key, value)
        }
    }

    static func lyricsLines(in text: String) -> [(timeTags: Substring, content: Substring, translation: Substring?)] {
        legacyLyricsLineRegex.matches(in: text).map { match in
            (match[1]!.content, match[2]!.content, match[3]?.content)
        }
    }

    static func attachmentLines(in text: String) -> [(lastTimeTag: Substring, tag: Substring, content: Substring)] {
        legacyLyricsLineAttachmentRegex.matches(in: text).map { match in
            (match[1]!.content, match[2]!.content, match[3]?.content ?? "")
        }
    }

    static func timeTags(in text: String) -> [(minutes: Substring, seconds: Substring)] {
        legacyTimeTagRegex.matches(in: text).map { match in
            (match[1]!.content, match[2]!.content)
        }
    }

    static func base60Time(in text: String) -> (minutes: Substring?, seconds: Substring)? {
        legacyBase60TimeRegex.firstMatch(in: text).map { match in
            (match[1]?.content, match[2]!.content)
        }
    }

    static func inlineTimeTags(in text: String) -> [Substring] {
        legacyTimeLineAttachmentRegex.matches(in: text).map { $0[1]!.content }
    }

    static func inlineTimeTagDuration(in text: String) -> Substring? {
        legacyTimeLineAttachmentDurationRegex.firstMatch(in: text).map { $0[1]!.content }
    }

    static func rangeAttributes(in text: String) -> [Substring] {
        legacyRangeAttachmentRegex.matches(in: text).map { $0[1]!.content }
    }
}
