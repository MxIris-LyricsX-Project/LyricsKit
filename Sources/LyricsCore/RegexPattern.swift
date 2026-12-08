import Foundation
import RegexBuilder

// The patterns LyricsCore reads lyrics text with.
//
// Every one of them matches one Unicode scalar at a time
// (`.matchingSemantics(.unicodeScalar)`), as the NSRegularExpression patterns
// they replaced did. Swift's default reads "\r\n", or a letter and its
// combining mark, as one character and finds different matches.
// LyricsPatternDifferentialTests compares each pattern, match by match, with
// its predecessor, kept frozen in Tests/LyricsKitTests/Support.
//
// LyricsPatternMatching is what the rest of LyricsCore calls; for one release
// it can still answer with the predecessors instead (LegacyRegexPattern.swift).

/// One time tag, `[mm:ss]` or `[mm:ss.xx]`, minutes optionally signed. No captures.
private let timeTag = Regex {
    "["
    Optionally(.anyOf("+-"))
    OneOrMore(.digit)
    ":"
    OneOrMore(.digit)
    Optionally {
        "."
        OneOrMore(.digit)
    }
    "]"
}

/// A time tag's minutes and seconds: `[-1:02.5]` gives `-1` and `02.5`.
let timeTagRegex: Regex<(Substring, Substring, Substring)> = Regex {
    "["
    Capture {
        Optionally(.anyOf("-+"))
        OneOrMore(.digit)
    }
    ":"
    Capture {
        OneOrMore(.digit)
        Optionally {
            "."
            OneOrMore(.digit)
        }
    }
    "]"
}
.matchingSemantics(.unicodeScalar)

/// A line that is one ID tag, `[key:value]`, and not a time tag: the key, and
/// the value, which runs to the line's last `]`.
let id3TagRegex: Regex<(Substring, Substring, Substring)> = Regex {
    Anchor.startOfLine
    NegativeLookahead { timeTag }
    "["
    Capture { OneOrMore(.anyNonNewline, .reluctant) }
    ":"
    Capture { OneOrMore(.anyNonNewline) }
    "]"
    Anchor.endOfLine
}
.matchingSemantics(.unicodeScalar)

/// A lyrics line: its time tags, its content, and the translation in 【】, if
/// any. A line whose time tags are followed by `[` is an attachment line and
/// does not match.
let lyricsLineRegex: Regex<(Substring, Substring, Substring, Substring?)> = Regex {
    Anchor.startOfLine
    Capture { OneOrMore { timeTag } }
    NegativeLookahead { "[" }
    Capture { ZeroOrMore(CharacterClass.anyOf(["【", "\n", "\r"] as [Character]).inverted) }
    Optionally {
        "【"
        Capture { ZeroOrMore(.anyNonNewline) }
        "】"
    }
}
.matchingSemantics(.unicodeScalar)

/// The `[length:]` tag's value, `m:ss` or `ss`, either with a fraction: the
/// minutes, if given, and the seconds. The fraction separator is any
/// character, as it always was.
let base60TimeRegex: Regex<(Substring, Substring?, Substring)> = Regex {
    Anchor.startOfSubject
    ZeroOrMore(.whitespace)
    Optionally {
        Capture { OneOrMore(.digit) }
        ":"
    }
    Capture {
        OneOrMore(.digit)
        Optionally {
            CharacterClass.anyNonNewline
            OneOrMore(.digit)
        }
    }
    ZeroOrMore(.whitespace)
    Anchor.endOfSubjectBeforeNewline
}
.matchingSemantics(.unicodeScalar)

/// An attachment line, `[mm:ss][tag]content`: its last time tag (a line with
/// several captures only the last), the tag, and the content.
let lyricsLineAttachmentRegex: Regex<(Substring, Substring, Substring, Substring)> = Regex {
    Anchor.startOfLine
    OneOrMore { Capture { timeTag } }
    "["
    Capture { OneOrMore(.anyNonNewline, .reluctant) }
    "]"
    Capture { ZeroOrMore(.anyNonNewline) }
}
.matchingSemantics(.unicodeScalar)

/// An inline time tag, `<milliseconds,index>`, without the angle brackets.
let timeLineAttachmentRegex: Regex<(Substring, Substring)> = Regex {
    "<"
    Capture {
        OneOrMore(.digit)
        ","
        OneOrMore(.digit)
    }
    ">"
}
.matchingSemantics(.unicodeScalar)

/// An inline time tag line's duration, `<milliseconds>`, without the angle brackets.
let timeLineAttachmentDurationRegex: Regex<(Substring, Substring)> = Regex {
    "<"
    Capture { OneOrMore(.digit) }
    ">"
}
.matchingSemantics(.unicodeScalar)

/// A range attribute, `<content,start,end>`, without the angle brackets.
let rangeAttachmentRegex: Regex<(Substring, Substring)> = Regex {
    "<"
    Capture {
        OneOrMore(CharacterClass.anyOf(",").inverted)
        ","
        OneOrMore(.digit)
        ","
        OneOrMore(.digit)
    }
    ">"
}
.matchingSemantics(.unicodeScalar)
