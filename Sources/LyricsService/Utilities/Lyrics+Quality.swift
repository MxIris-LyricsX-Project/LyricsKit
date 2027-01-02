import Foundation
import LyricsCore

// Weighted average of artist / title / duration similarity, each clamped to
// [0, 1]. Artist outweighs title so that a result whose artist matches the
// query but whose title is only a substring (e.g. "Song Title (Live)") still
// ranks above a result whose title is exact but artist is unrelated.
private let artistWeight = 0.45
private let titleWeight = 0.40
private let durationWeight = 0.15

private let translationBonus = 0.05
private let inlineTimeTagBonus = 0.05

// Neutral score returned when the search side or the lyrics side did not
// supply the field — neither reward nor penalty.
private let neutralScore = 0.6
// The lyrics did declare a field but the user provided a non-empty query for
// it; a missing tag is a mild negative signal, not silence.
private let missingTagScore = 0.3
// Floor for duration when the absolute delta is >= 10 seconds.
private let minimalDurationQuality = 0.5

// Subtracted when the candidate's title looks like an instrumental /
// karaoke / off-vocal variant but the user wasn't asking for one. Sized
// to outweigh the small similarity tie between "Song" and "Song (伴奏)"
// without sinking the candidate so far that it disappears.
private let alternateVersionPenalty = 0.3

// Two lengths further apart than this share of the longer one belong to two
// recordings of the song: a live take, a remix, a cut.
private let anotherRecordingLengthTolerance = 0.12

// Subtracted when the lyrics belong to another recording than the one searched
// for, whose times fit it nowhere. The duration's own weight costs them 0.075,
// less than a translation and word timing win back, so another version could
// still come first. They stay in the results, for the song no other lyrics are
// found for.
private let anotherRecordingPenalty = 0.3

// Subtracted when the lyrics belong to another song. As much as for another
// recording, so that the two stay as far apart as their names and lengths put
// them, or a song that happens to be as long as the one playing would pass the
// right words at other times. Lyrics can lose both: a source may only name the
// artist in another language, and then the length still has to tell its versions
// apart.
private let anotherSongPenalty = 0.3

// Two names with more of their characters in common than this are one, spelled
// two ways. 情书 and 情网 share half, "Hello" and "Halo" six in ten.
private let sameNameSimilarity = 0.6

// What sets a suffix or a translation off from a title, and one artist from the
// next. Full-width ones are folded to these first.
private let titleSeparators = ["(", ")", "[", "]", "【", "】", "/", " - ", " – ", " — "]
private let artistSeparators = [
    "(", ")", "[", "]", "【", "】", "/", ",", "、", "&", ";",
    " featuring ", " feat. ", " feat ", " ft. ",
]

// Title fragments that mark an accompaniment / off-vocal variant users
// almost never want lyrics for. Matched case-insensitively as substrings,
// so "(Instrumental)", "Karaoke ver.", and "纯音乐版" all trigger.
// Single-word abbreviations like "MR" are intentionally left out because
// they collide with normal song titles ("Mr. Brightside").
private let alternateVersionKeywords: [String] = [
    "伴奏", "无人声", "纯音乐", "卡拉ok", "伴唱",
    "instrumental", "inst.", "karaoke",
    "off vocal", "off-vocal", "offvocal",
    "acapella", "a capella",
]

extension Lyrics {
    public var quality: Double {
        if let cached = metadata.quality {
            return cached
        }
        let base = artistQuality * artistWeight
                 + titleQuality * titleWeight
                 + durationQuality * durationWeight
        var quality = max(0.0, min(1.0, base))
        if metadata.hasTranslation {
            quality += translationBonus
        }
        if metadata.attachmentTags.contains(.timetag) {
            quality += inlineTimeTagBonus
        }
        if isUnwantedAlternateVersion {
            quality -= alternateVersionPenalty
        }
        if isOfAnotherSong {
            quality -= anotherSongPenalty
        }
        if isOfAnotherRecording {
            quality -= anotherRecordingPenalty
        }
        metadata.quality = quality
        return quality
    }

    /// True when the lyrics' title carries an alternate-version marker
    /// (instrumental, karaoke, off-vocal, …) that the search request did
    /// not also ask for. Pushes accompaniment lyrics behind the real
    /// vocal version when both come back for the same song.
    private var isUnwantedAlternateVersion: Bool {
        guard let title = idTags[.title] else { return false }
        let titleLowered = title.lowercased()
        guard alternateVersionKeywords.contains(where: { titleLowered.contains($0) }) else {
            return false
        }
        let searchText: String
        switch metadata.request?.searchTerm {
        case .info(let searchTitle, _)?:
            searchText = searchTitle.lowercased()
        case .keyword(let keyword)?:
            searchText = keyword.lowercased()
        case nil:
            return true
        }
        return !alternateVersionKeywords.contains(where: { searchText.contains($0) })
    }

    /// True when the title or the artist cannot be the one searched for. A
    /// missing one proves nothing, and neither does a keyword, which does not
    /// say which part of it names which.
    ///
    /// The scores above cannot tell: they compare letters in order, which finds
    /// all of "Style" in "Shake It Off (Taylor's Version)" and little of
    /// "Beatles" in "The Beatles".
    var isOfAnotherSong: Bool {
        guard case .info(let searchTitle, let searchArtist)? = metadata.request?.searchTerm else {
            return false
        }
        return !isOneTitle(idTags[.title] ?? "", searchTitle)
            || !isOneArtist(idTags[.artist] ?? "", searchArtist)
    }

    /// True when the lyrics' length says they were timed to another recording
    /// than the one searched for. Not when either length is unknown: that
    /// proves nothing.
    private var isOfAnotherRecording: Bool {
        guard let length, length > 0,
              let searchDuration = metadata.request?.duration, searchDuration > 0 else {
            return false
        }
        return abs(length - searchDuration) / max(length, searchDuration) > anotherRecordingLengthTolerance
    }

    public func isMatched() -> Bool {
        guard let artist = idTags[.artist],
              let title = idTags[.title] else {
            return false
        }
        switch metadata.request?.searchTerm {
        case .info(let searchTitle, let searchArtist)?:
            return title.isCaseInsensitiveSimilar(to: searchTitle)
                && artist.isCaseInsensitiveSimilar(to: searchArtist)
        case .keyword(let keyword)?:
            return title.isCaseInsensitiveSimilar(to: keyword)
                && artist.isCaseInsensitiveSimilar(to: keyword)
        case nil:
            return false
        }
    }

    private var artistQuality: Double {
        switch metadata.request?.searchTerm {
        case .info(_, let searchArtist)?:
            guard !searchArtist.isEmpty else { return neutralScore }
            guard let artist = idTags[.artist], !artist.isEmpty else { return missingTagScore }
            return clampedSimilarity(artist.lowercased(), searchArtist.lowercased())
        case .keyword(let keyword)?:
            guard let artist = idTags[.artist], !artist.isEmpty else { return neutralScore }
            return clampedContainmentSimilarity(artist.lowercased(), in: keyword.lowercased())
        case nil:
            return neutralScore
        }
    }

    private var titleQuality: Double {
        switch metadata.request?.searchTerm {
        case .info(let searchTitle, _)?:
            guard !searchTitle.isEmpty else { return neutralScore }
            guard let title = idTags[.title], !title.isEmpty else { return missingTagScore }
            return clampedSimilarity(title.lowercased(), searchTitle.lowercased())
        case .keyword(let keyword)?:
            guard let title = idTags[.title], !title.isEmpty else { return neutralScore }
            return clampedContainmentSimilarity(title.lowercased(), in: keyword.lowercased())
        case nil:
            return neutralScore
        }
    }

    private var durationQuality: Double {
        guard let duration = length,
              let searchDuration = metadata.request?.duration, searchDuration > 0 else {
            return neutralScore
        }
        let dt = abs(searchDuration - duration)
        guard dt < 10 else {
            return minimalDurationQuality
        }
        return 1 - pow(dt / 10, 2) * (1 - minimalDurationQuality)
    }
}

extension String {
    fileprivate func distance(to other: String, substitutionCost: Int = 1, insertionCost: Int = 1, deletionCost: Int = 1) -> Int {
        var d = Array(0 ... other.count)
        var t = 0
        for c1 in self {
            t = d[0]
            d[0] += 1
            for (i, c2) in other.enumerated() {
                let t2 = d[i + 1]
                if c1 == c2 {
                    d[i + 1] = t
                } else {
                    d[i + 1] = Swift.min(t + substitutionCost, d[i] + insertionCost, t2 + deletionCost)
                }
                t = t2
            }
        }
        return d.last!
    }

    fileprivate func isCaseInsensitiveSimilar(to string: String) -> Bool {
        let s1 = lowercased()
        let s2 = string.lowercased()
        return s1.contains(s2) || s2.contains(s1)
    }
}

private func clampedSimilarity(_ a: String, _ b: String) -> Double {
    return max(0.0, min(1.0, similarity(s1: a, s2: b)))
}

private func clampedContainmentSimilarity(_ a: String, in b: String) -> Double {
    return max(0.0, min(1.0, similarity(s1: a, in: b)))
}

private func similarity(s1: String, s2: String) -> Double {
    let len = min(s1.count, s2.count)
    guard len > 0 else { return 0 }
    let diff = min(s1.distance(to: s2, insertionCost: 0), s1.distance(to: s2, deletionCost: 0))
    return Double(len - diff) / Double(len)
}

private func similarity(s1: String, in s2: String) -> Double {
    let len = max(s1.count, s2.count)
    guard len > 0 else { return 1 }
    let diff = s1.distance(to: s2, insertionCost: 0)
    return Double(len - diff) / Double(len)
}

/// Whether two titles can be one, written two ways. Only what comes before the
/// first separator is looked for in the other title: what follows may be a
/// suffix other songs have as well, such as "(Live)". A title that merely starts
/// with the other one, 后来的我们 and 后来, cannot be told from one with a suffix.
private func isOneTitle(_ title: String, _ otherTitle: String) -> Bool {
    let parts = nameParts(of: title, separators: titleSeparators)
    let otherParts = nameParts(of: otherTitle, separators: titleSeparators)
    guard let name = parts.first, let otherName = otherParts.first else { return true }
    return otherParts.joined().contains(name)
        || parts.joined().contains(otherName)
        || wholeSimilarity(name, otherName) > sameNameSimilarity
}

/// Whether two artist names can be one, written two ways. One artist in common
/// is enough: sources differ in who they list, and in which order.
private func isOneArtist(_ artist: String, _ otherArtist: String) -> Bool {
    let parts = nameParts(of: artist, separators: artistSeparators)
    let otherParts = nameParts(of: otherArtist, separators: artistSeparators)
    guard !parts.isEmpty, !otherParts.isEmpty else { return true }
    let whole = parts.joined()
    let otherWhole = otherParts.joined()
    return parts.contains { otherWhole.contains($0) }
        || otherParts.contains { whole.contains($0) }
        || wholeSimilarity(whole, otherWhole) > sameNameSimilarity
}

/// The letters and digits of each part of a name, without what sources write
/// differently: case, width, accents, punctuation, spaces, and traditional or
/// simplified Chinese.
private func nameParts(of name: String, separators: [String]) -> [String] {
    let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    let simplified = folded.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? folded
    return separators
        .reduce([simplified]) { parts, separator in
            parts.flatMap { $0.components(separatedBy: separator) }
        }
        .map { part in part.filter { $0.isLetter || $0.isNumber } }
        .filter { !$0.isEmpty }
}

/// How much of the longer name the two share, from 0 to 1.
private func wholeSimilarity(_ name: String, _ otherName: String) -> Double {
    1 - Double(name.distance(to: otherName)) / Double(max(name.count, otherName.count))
}
