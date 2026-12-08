import Foundation

/// What LyricsCore reads out of lyrics text, found with the patterns
/// `LyricsPatternEngine.current` names.
///
/// Only finding the pieces depends on the engine. Everything done with them
/// afterwards (trimming, converting to numbers, sorting, attaching) is shared
/// and stays where the pieces are used.
enum LyricsPatternMatching {
    /// Lines that are one `[key:value]` ID tag: each key and value, untrimmed.
    static func identifierTags(in text: String) -> [(key: Substring, value: Substring)] {
        switch LyricsPatternEngine.current {
        case .regexBuilder:
            return text.matches(of: id3TagRegex).map { match in
                let (_, key, value) = match.output
                return (key, value)
            }
        case .legacy:
            return LegacyLyricsPatternMatching.identifierTags(in: text)
        }
    }

    /// Lyrics lines: each line's time tags, content, and translation in 【】, if any.
    static func lyricsLines(in text: String) -> [(timeTags: Substring, content: Substring, translation: Substring?)] {
        switch LyricsPatternEngine.current {
        case .regexBuilder:
            return text.matches(of: lyricsLineRegex).map { match in
                let (_, timeTags, content, translation) = match.output
                return (timeTags, content, translation)
            }
        case .legacy:
            return LegacyLyricsPatternMatching.lyricsLines(in: text)
        }
    }

    /// Attachment lines, `[mm:ss][tag]content`: each line's last time tag, tag and content.
    static func attachmentLines(in text: String) -> [(lastTimeTag: Substring, tag: Substring, content: Substring)] {
        switch LyricsPatternEngine.current {
        case .regexBuilder:
            return text.matches(of: lyricsLineAttachmentRegex).map { match in
                let (_, lastTimeTag, tag, content) = match.output
                return (lastTimeTag, tag, content)
            }
        case .legacy:
            return LegacyLyricsPatternMatching.attachmentLines(in: text)
        }
    }

    /// Each time tag's minutes and seconds.
    static func timeTags(in text: String) -> [(minutes: Substring, seconds: Substring)] {
        switch LyricsPatternEngine.current {
        case .regexBuilder:
            return text.matches(of: timeTagRegex).map { match in
                let (_, minutes, seconds) = match.output
                return (minutes, seconds)
            }
        case .legacy:
            return LegacyLyricsPatternMatching.timeTags(in: text)
        }
    }

    /// A `[length:]` value's minutes, if given, and seconds; `nil` when the
    /// value is not a length.
    static func base60Time(in text: String) -> (minutes: Substring?, seconds: Substring)? {
        switch LyricsPatternEngine.current {
        case .regexBuilder:
            return text.firstMatch(of: base60TimeRegex).map { match in
                let (_, minutes, seconds) = match.output
                return (minutes, seconds)
            }
        case .legacy:
            return LegacyLyricsPatternMatching.base60Time(in: text)
        }
    }

    /// Each inline time tag, `milliseconds,index`.
    static func inlineTimeTags(in text: String) -> [Substring] {
        switch LyricsPatternEngine.current {
        case .regexBuilder:
            return text.matches(of: timeLineAttachmentRegex).map(\.output.1)
        case .legacy:
            return LegacyLyricsPatternMatching.inlineTimeTags(in: text)
        }
    }

    /// The first `<milliseconds>` duration, without the angle brackets.
    static func inlineTimeTagDuration(in text: String) -> Substring? {
        switch LyricsPatternEngine.current {
        case .regexBuilder:
            return text.firstMatch(of: timeLineAttachmentDurationRegex)?.output.1
        case .legacy:
            return LegacyLyricsPatternMatching.inlineTimeTagDuration(in: text)
        }
    }

    /// Each range attribute, `content,start,end`.
    static func rangeAttributes(in text: String) -> [Substring] {
        switch LyricsPatternEngine.current {
        case .regexBuilder:
            return text.matches(of: rangeAttachmentRegex).map(\.output.1)
        case .legacy:
            return LegacyLyricsPatternMatching.rangeAttributes(in: text)
        }
    }
}

/// The positions, in seconds, of the time tags in `timeTags`.
///
/// Traps on a time tag whose digits are not ASCII (`[１:00]`): the patterns
/// take any decimal digit, `Double(_:)` does not.
func resolveTimeTag(_ timeTags: String) -> [TimeInterval] {
    LyricsPatternMatching.timeTags(in: timeTags).map { timeTag in
        let minutes = Double(timeTag.minutes)!
        let seconds = Double(timeTag.seconds)!
        return minutes * 60 + seconds
    }
}
