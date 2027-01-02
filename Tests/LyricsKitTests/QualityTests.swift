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

    /// The times of another recording fit the playing one nowhere, so nothing
    /// else its lyrics offer makes up for that: not a translation and word
    /// timing, nor the 0.25 LyricsX adds on top for the playing app's own
    /// source and a matching cover.
    @Test func lyricsOfAnotherRecordingRankBelowPlainOnesOfThePlayingOne() {
        let playing = makeLyrics(title: "曾经你说", artist: "赵乃吉", length: 254)
        attach(playing, searchTitle: "曾经你说", searchArtist: "赵乃吉", duration: 254)

        let other = makeLyrics(title: "曾经你说", artist: "赵乃吉", length: 206,
                               hasTranslation: true, hasTimeTag: true)
        attach(other, searchTitle: "曾经你说", searchArtist: "赵乃吉", duration: 254)

        #expect(playing.quality > other.quality + 0.25)
    }

    /// Either way round: a longer recording and a shorter one.
    @Test(arguments: [(200.0, 226.0, 228.0), (250.0, 221.0, 219.0)])
    func anotherRecordingIsOneMoreThanTwelvePercentLongerOrShorter(
        playingLength: Double, withinLength: Double, beyondLength: Double
    ) {
        let within = makeLyrics(title: "Song", artist: "Artist", length: withinLength)
        attach(within, searchTitle: "Song", searchArtist: "Artist", duration: playingLength)
        let beyond = makeLyrics(title: "Song", artist: "Artist", length: beyondLength)
        attach(beyond, searchTitle: "Song", searchArtist: "Artist", duration: playingLength)

        #expect(abs(within.quality - 0.925) < 0.001)
        #expect(abs(beyond.quality - 0.625) < 0.001)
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
    /// the song the same, and their lengths still have to tell them apart.
    @Test func anArtistSpelledAnotherWayDoesNotHideAnotherRecording() {
        let playing = makeLyrics(title: "晴天", artist: "周杰伦", length: 269)
        attach(playing, searchTitle: "晴天", searchArtist: "Jay Chou", duration: 269)

        let other = makeLyrics(title: "晴天", artist: "周杰伦", length: 200,
                               hasTranslation: true, hasTimeTag: true)
        attach(other, searchTitle: "晴天", searchArtist: "Jay Chou", duration: 269)

        #expect(playing.quality > other.quality + 0.1)
    }

    /// The playing recording under a title with another apostrophe and a suffix.
    @Test func aTitleSpelledAnotherWayIsNotTakenForAnotherSong() {
        let playing = makeLyrics(title: "Can't Stop – 2014 Remaster", artist: "Red Hot Chili Peppers", length: 269)
        attach(playing, searchTitle: "Can’t Stop", searchArtist: "Red Hot Chili Peppers", duration: 269)

        let live = makeLyrics(title: "Can’t Stop", artist: "Red Hot Chili Peppers", length: 330)
        attach(live, searchTitle: "Can’t Stop", searchArtist: "Red Hot Chili Peppers", duration: 269)

        #expect(playing.quality > live.quality + 0.2)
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

    @Test(arguments: [
        ("曾经你说", "曾经你说 (苦ferry版)"),
        ("聽媽媽的話", "听妈妈的话"),
        ("Secret (不能說的秘密)", "不能说的秘密"),
        ("Love Call（恋爱来电）", "恋爱来电 (Love Call)"),
        ("恋爱来电 / Love Call", "Love Call / 恋爱来电"),
        ("君の知らない物語", "你不知道的故事 (君の知らない物語)"),
        ("LILAC", "라일락 (LILAC)"),
        ("Blood Sweat & Tears", "피 땀 눈물 (Blood, Sweat & Tears)"),
        ("Senbon Zakura", "千本桜 (Senbonzakura)"),
        ("Pina Colada Song", "Escape (The Piña Colada Song)"),
        ("Don't Stop Me Now - Remastered 2011", "Don’t Stop Me Now"),
        ("What’s My Name", "What's My Name? feat. Drake"),
        ("Satisfaction", "(I Can't Get No) Satisfaction"),
        ("...", "?"),
    ])
    func oneTitleWrittenTwoWaysIsOneSong(searchTitle: String, title: String) {
        let lyrics = makeLyrics(title: title, artist: "Artist")
        attach(lyrics, searchTitle: searchTitle, searchArtist: "Artist")
        #expect(!lyrics.isOfAnotherSong)

        let swapped = makeLyrics(title: searchTitle, artist: "Artist")
        attach(swapped, searchTitle: title, searchArtist: "Artist")
        #expect(!swapped.isOfAnotherSong)
    }

    @Test(arguments: [
        ("The Beatles", "Beatles"),
        ("周杰伦", "温岚,周杰伦"),
        ("周杰伦 & 费玉清", "费玉清,周杰伦"),
        ("張學友", "张学友"),
        ("邓紫棋", "G.E.M.邓紫棋"),
        ("BTS", "방탄소년단 (BTS)"),
        ("Bruno Mars, Mark Ronson", "Mark Ronson feat. Bruno Mars"),
    ])
    func oneArtistWrittenTwoWaysIsOneArtist(searchArtist: String, artist: String) {
        let lyrics = makeLyrics(title: "Song", artist: artist)
        attach(lyrics, searchTitle: "Song", searchArtist: searchArtist)
        #expect(!lyrics.isOfAnotherSong)

        let swapped = makeLyrics(title: "Song", artist: searchArtist)
        attach(swapped, searchTitle: "Song", searchArtist: artist)
        #expect(!swapped.isOfAnotherSong)
    }

    @Test(arguments: [
        ("Style", "Shake It Off (Taylor's Version)"),
        ("Style (Taylor's Version)", "Shake It Off (Taylor's Version)"),
        ("情书 (Live)", "情网 (Live)"),
        ("晴天", "阴天"),
        ("봄날", "봄비"),
        ("Hello", "Halo"),
        ("Let It Be", "Ticket To Ride"),
        ("Yesterday", "Strawberry Fields Forever"),
    ])
    func anotherTitleIsAnotherSong(searchTitle: String, title: String) {
        let lyrics = makeLyrics(title: title, artist: "Artist")
        attach(lyrics, searchTitle: searchTitle, searchArtist: "Artist")
        #expect(lyrics.isOfAnotherSong)
    }

    @Test(arguments: [("赵乃吉", "书文哥哥"), ("张学友", "张信哲"), ("Queen", "Green Day"), ("yihuik 苡慧", "容祖儿,姚晓棠")])
    func anotherArtistIsAnotherSong(searchArtist: String, artist: String) {
        let lyrics = makeLyrics(title: "Song", artist: artist)
        attach(lyrics, searchTitle: "Song", searchArtist: searchArtist)
        #expect(lyrics.isOfAnotherSong)
    }

    /// 0.685: the title and the length match, and the missing artist costs what
    /// it always did.
    @Test func lyricsWithoutAnArtistAreNotTakenForAnotherSong() {
        let lyrics = makeLyrics(title: "曾经你说", artist: nil, length: 254)
        attach(lyrics, searchTitle: "曾经你说", searchArtist: "赵乃吉", duration: 254)

        #expect(abs(lyrics.quality - 0.685) < 0.001)
    }

    @Test func aLengthNobodyKnowsIsNotAnotherRecording() {
        let withoutLength = makeLyrics(title: "Song", artist: "Artist")
        attach(withoutLength, searchTitle: "Song", searchArtist: "Artist", duration: 254)
        let withoutSearchDuration = makeLyrics(title: "Song", artist: "Artist", length: 206)
        attach(withoutSearchDuration, searchTitle: "Song", searchArtist: "Artist")

        #expect(abs(withoutLength.quality - 0.94) < 0.001)
        #expect(abs(withoutSearchDuration.quality - 0.94) < 0.001)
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
