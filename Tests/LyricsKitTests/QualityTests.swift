import Testing
import Foundation
import LyricsCore
@testable import LyricsService

private func makeLyrics(title: String?, artist: String?, length: Double? = nil,
                       hasTranslation: Bool = false, hasTimeTag: Bool = false) -> Lyrics {
    var lrc = "[00:00.00]hello\n[00:05.00]world\n"
    if hasTranslation {
        lrc += "[00:00.00]你好|你好\n"
    }
    let lyrics = Lyrics(lrc)!
    if let title { lyrics.idTags[.title] = title }
    if let artist { lyrics.idTags[.artist] = artist }
    if let length { lyrics.length = length }
    if hasTimeTag {
        lyrics.metadata.attachmentTags.insert(.timetag)
    }
    if hasTranslation {
        // Force translation tag explicitly — Lyrics(LRC) initialiser does pick
        // up `|` translations but the test wants to be explicit about intent.
        lyrics.metadata.attachmentTags.insert(.translation())
    }
    return lyrics
}

private func attach(_ lyrics: Lyrics, searchTitle: String, searchArtist: String,
                    duration: Double = 0) {
    let request = LyricsSearchRequest(
        searchTerm: .info(title: searchTitle, artist: searchArtist),
        duration: duration,
        limit: 5
    )
    lyrics.metadata.request = request
}

struct QualityTests {

    @Test func qualityIsFiniteForExactTitleMatch() {
        // Reproduces the historical NaN bug: title matched the search query
        // exactly while artist was unrelated. Old formula produced NaN because
        // the per-factor multiplier exceeded `qualityMixBound`, which made the
        // product negative and the cube root undefined.
        let lyrics = makeLyrics(title: "爱情讯息", artist: "郭静")
        attach(lyrics, searchTitle: "爱情讯息", searchArtist: "yihuik 苡慧")
        let quality = lyrics.quality
        #expect(quality.isFinite)
        #expect(quality >= 0 && quality <= 1.1)
    }

    @Test func qualityIsFiniteWhenAllFieldsMatch() {
        let lyrics = makeLyrics(title: "Over", artist: "yihuik 苡慧/白静晨", length: 155)
        attach(lyrics, searchTitle: "Over", searchArtist: "yihuik 苡慧/白静晨", duration: 155)
        let quality = lyrics.quality
        #expect(quality.isFinite)
        #expect(quality > 0.9)
    }

    @Test func artistMatchOutranksTitleOnlyMatch() {
        // The user's bug report: title-exact-but-wrong-artist (郭静) was
        // ranking above artist-exact-but-title-partial (yihuik 苡慧 with a
        // bracketed suffix). The new weighting must reverse that.
        let wrongArtist = makeLyrics(title: "爱情讯息", artist: "郭静")
        attach(wrongArtist, searchTitle: "爱情讯息", searchArtist: "yihuik 苡慧")

        let rightArtist = makeLyrics(title: "爱情讯息 (想念变成空气在叹息)", artist: "yihuik 苡慧")
        attach(rightArtist, searchTitle: "爱情讯息", searchArtist: "yihuik 苡慧")

        #expect(rightArtist.quality > wrongArtist.quality)
    }

    @Test func artistExactBeatsArtistUnrelated() {
        let unrelated = makeLyrics(title: "爱情讯息", artist: "容祖儿,姚晓棠")
        attach(unrelated, searchTitle: "爱情讯息", searchArtist: "yihuik 苡慧")

        let matched = makeLyrics(title: "爱情讯息", artist: "yihuik 苡慧")
        attach(matched, searchTitle: "爱情讯息", searchArtist: "yihuik 苡慧")

        #expect(matched.quality > unrelated.quality)
    }

    @Test func missingArtistTagIsPenalisedButFinite() {
        let lyrics = makeLyrics(title: "Over", artist: nil)
        attach(lyrics, searchTitle: "Over", searchArtist: "yihuik 苡慧")
        let quality = lyrics.quality
        #expect(quality.isFinite)
        #expect(quality < 0.8)
    }

    @Test func emptySearchArtistIsNeutral() {
        // When the caller does not supply an artist, two results that differ
        // only in artist text should land at the same artist score (neutral).
        let a = makeLyrics(title: "Over", artist: "Foo")
        attach(a, searchTitle: "Over", searchArtist: "")
        let b = makeLyrics(title: "Over", artist: "Bar")
        attach(b, searchTitle: "Over", searchArtist: "")
        #expect(a.quality == b.quality)
    }

    @Test func translationAndTimeTagBonusesAdd() {
        let plain = makeLyrics(title: "Over", artist: "yihuik 苡慧")
        attach(plain, searchTitle: "Over", searchArtist: "yihuik 苡慧")

        let bonused = makeLyrics(title: "Over", artist: "yihuik 苡慧",
                                 hasTranslation: true, hasTimeTag: true)
        attach(bonused, searchTitle: "Over", searchArtist: "yihuik 苡慧")

        #expect(bonused.quality > plain.quality)
        let delta = bonused.quality - plain.quality
        // Two bonuses of 0.05 each.
        #expect(abs(delta - 0.10) < 0.001)
    }

    @Test func durationCloseToQueryRanksAboveDurationFar() {
        let close = makeLyrics(title: "Over", artist: "yihuik 苡慧", length: 155)
        attach(close, searchTitle: "Over", searchArtist: "yihuik 苡慧", duration: 155)

        let far = makeLyrics(title: "Over", artist: "yihuik 苡慧", length: 240)
        attach(far, searchTitle: "Over", searchArtist: "yihuik 苡慧", duration: 155)

        #expect(close.quality > far.quality)
    }

    /// The times of another recording fit the playing one nowhere, and a
    /// translation and word timing at the wrong times do not make up for that.
    @Test func lyricsOfAnotherRecordingRankBelowPlainOnesOfThePlayingOne() {
        let playing = makeLyrics(title: "曾经你说", artist: "赵乃吉", length: 254)
        attach(playing, searchTitle: "曾经你说", searchArtist: "赵乃吉", duration: 254)

        let other = makeLyrics(title: "曾经你说", artist: "赵乃吉", length: 206,
                               hasTranslation: true, hasTimeTag: true)
        attach(other, searchTitle: "曾经你说", searchArtist: "赵乃吉", duration: 254)

        #expect(playing.quality > other.quality + 0.05)
    }

    /// Either way round: a longer recording and a shorter one.
    @Test(arguments: [(200.0, 226.0, 228.0), (250.0, 221.0, 219.0)])
    func anotherRecordingIsOneMoreThanTwelvePercentLongerOrShorter(
        playingLength: Double, withinLength: Double, beyondLength: Double
    ) {
        let within = makeLyrics(title: "Song", artist: "Artist", length: withinLength,
                                hasTranslation: true, hasTimeTag: true)
        attach(within, searchTitle: "Song", searchArtist: "Artist", duration: playingLength)
        let beyond = makeLyrics(title: "Song", artist: "Artist", length: beyondLength,
                                hasTranslation: true, hasTimeTag: true)
        attach(beyond, searchTitle: "Song", searchArtist: "Artist", duration: playingLength)

        #expect(abs(within.quality - 1.025) < 0.001)
        #expect(abs(beyond.quality - 0.925) < 0.001)
    }

    /// The right words at the wrong times are still better than the words of
    /// another song, even one exactly as long as the one playing, and found in
    /// the playing app's own source, for which LyricsX adds 0.1.
    @Test func anotherSongStaysBelowAnotherRecordingOfTheRightOne() {
        let otherRecording = makeLyrics(title: "曾经你说", artist: "赵乃吉", length: 206)
        attach(otherRecording, searchTitle: "曾经你说", searchArtist: "赵乃吉", duration: 254)

        let otherSong = makeLyrics(title: "总以为来日方长", artist: "赵乃吉", length: 254,
                                   hasTranslation: true, hasTimeTag: true)
        attach(otherSong, searchTitle: "曾经你说", searchArtist: "赵乃吉", duration: 254)
        let otherArtist = makeLyrics(title: "曾经你说", artist: "书文哥哥", length: 254,
                                     hasTranslation: true, hasTimeTag: true)
        attach(otherArtist, searchTitle: "曾经你说", searchArtist: "赵乃吉", duration: 254)

        #expect(otherRecording.quality > otherSong.quality + 0.1)
        #expect(otherRecording.quality > otherArtist.quality + 0.1)
    }

    /// The player says "Jay Chou", the source 周杰伦. That costs every version of
    /// the song the same, and their lengths still tell them apart.
    @Test func anArtistSpelledAnotherWayDoesNotHideAnotherRecording() {
        let playing = makeLyrics(title: "晴天", artist: "周杰伦", length: 269)
        attach(playing, searchTitle: "晴天", searchArtist: "Jay Chou", duration: 269)

        let other = makeLyrics(title: "晴天", artist: "周杰伦", length: 200,
                               hasTranslation: true, hasTimeTag: true)
        attach(other, searchTitle: "晴天", searchArtist: "Jay Chou", duration: 269)

        #expect(playing.quality > other.quality + 0.05)
    }

    /// The playing recording under a title spelled a little differently, against
    /// a live take under the very title searched for.
    @Test(arguments: [
        ("Can’t Stop", "Can't Stop – 2014 Remaster"),
        ("You & I", "You and I"),
        ("Don't Stop Me Now - Remastered 2011", "Don’t Stop Me Now"),
    ])
    func aTitleSpelledAnotherWayStaysAboveAnotherRecording(searchTitle: String, title: String) {
        let playing = makeLyrics(title: title, artist: "Artist", length: 269)
        attach(playing, searchTitle: searchTitle, searchArtist: "Artist", duration: 269)

        let live = makeLyrics(title: searchTitle, artist: "Artist", length: 330,
                              hasTranslation: true, hasTimeTag: true)
        attach(live, searchTitle: searchTitle, searchArtist: "Artist", duration: 269)

        #expect(playing.quality > live.quality)
    }

    /// Two titles of two characters, one of them the same.
    @Test func anotherSongWithHalfTheTitleStaysBelowAnotherRecording() {
        let otherRecording = makeLyrics(title: "情书", artist: "张学友", length: 310)
        attach(otherRecording, searchTitle: "情书", searchArtist: "张学友", duration: 260)

        let otherSong = makeLyrics(title: "情网", artist: "张学友", length: 258,
                                   hasTranslation: true, hasTimeTag: true)
        attach(otherSong, searchTitle: "情书", searchArtist: "张学友", duration: 260)

        #expect(otherRecording.quality > otherSong.quality)
    }

    @Test func aLengthNobodyKnowsIsNotAnotherRecording() {
        let withoutLength = makeLyrics(title: "Song", artist: "Artist",
                                       hasTranslation: true, hasTimeTag: true)
        attach(withoutLength, searchTitle: "Song", searchArtist: "Artist", duration: 254)
        let withoutSearchDuration = makeLyrics(title: "Song", artist: "Artist", length: 206,
                                               hasTranslation: true, hasTimeTag: true)
        attach(withoutSearchDuration, searchTitle: "Song", searchArtist: "Artist")

        #expect(abs(withoutLength.quality - 1.04) < 0.001)
        #expect(abs(withoutSearchDuration.quality - 1.04) < 0.001)
    }

    @Test func instrumentalVariantRanksBelowVocalForSameSong() {
        // User's bug: searching "月亮爱过日落" returned the 伴奏 (accompaniment)
        // version above the real vocal version on NetEase because their
        // titles tied on similarity. The penalty should push the variant
        // strictly below the vocal version.
        let vocal = makeLyrics(title: "月亮爱过日落", artist: "yihuik 苡慧")
        attach(vocal, searchTitle: "月亮爱过日落", searchArtist: "yihuik 苡慧")

        let instrumental = makeLyrics(title: "月亮爱过日落 (伴奏)", artist: "yihuik 苡慧")
        attach(instrumental, searchTitle: "月亮爱过日落", searchArtist: "yihuik 苡慧")

        #expect(vocal.quality > instrumental.quality)
    }

    @Test func instrumentalKeywordsTriggerPenalty() {
        // Spot-check a handful of marker words across languages and casings.
        let markers = ["Instrumental", "(Karaoke)", "Off Vocal", "无人声 ver.", "纯音乐"]
        for marker in markers {
            let plain = makeLyrics(title: "Song", artist: "Artist")
            attach(plain, searchTitle: "Song", searchArtist: "Artist")

            let variant = makeLyrics(title: "Song \(marker)", artist: "Artist")
            attach(variant, searchTitle: "Song", searchArtist: "Artist")

            #expect(plain.quality > variant.quality,
                    "marker \"\(marker)\" did not lower the score")
        }
    }

    @Test func instrumentalNotPenalisedWhenUserSearchedForIt() {
        // If the user explicitly typed "伴奏" / "instrumental" / ... into
        // the title field, that is the version they want — don't penalise.
        let variant = makeLyrics(title: "月亮爱过日落 (伴奏)", artist: "yihuik 苡慧")
        attach(variant, searchTitle: "月亮爱过日落 伴奏", searchArtist: "yihuik 苡慧")

        let bareInstrumental = makeLyrics(title: "Song Instrumental", artist: "Artist")
        attach(bareInstrumental, searchTitle: "Song Instrumental", searchArtist: "Artist")

        // The variant has the marker matched on both sides — no penalty —
        // so its score should be on par with a normal exact title match.
        let baseline = makeLyrics(title: "Song", artist: "Artist")
        attach(baseline, searchTitle: "Song", searchArtist: "Artist")

        #expect(bareInstrumental.quality >= baseline.quality - 0.05)
        #expect(variant.quality > 0.7)
    }

    @Test func qualityIsCachedAfterFirstAccess() {
        let lyrics = makeLyrics(title: "Over", artist: "yihuik 苡慧")
        attach(lyrics, searchTitle: "Over", searchArtist: "yihuik 苡慧")
        let first = lyrics.quality
        // Mutating idTags would normally change the score, but the cache
        // should return the previously computed value.
        lyrics.idTags[.artist] = "completely different"
        let second = lyrics.quality
        #expect(first == second)
    }
}
