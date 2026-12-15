import Testing
import Foundation
@testable import LyricsService

struct AppleMusicProviderSearchTests {
    private static func makeSong(
        identifier: String,
        name: String,
        artistName: String
    ) -> AppleMusicCatalogSong {
        AppleMusicCatalogSong(
            id: identifier,
            name: name,
            artistName: artistName,
            albumName: nil,
            isrc: nil,
            durationInMillis: 240_000
        )
    }

    @Test(arguments: ["", "   "])
    func emptyOrWhitespaceArtistDoesNotDropResultsOrIssueFallbackSearch(artist: String) async throws {
        let catalogResult = [
            Self.makeSong(identifier: "1", name: "晴天", artistName: "周杰倫"),
        ]
        var queriedTerms: [String] = []

        let songs = try await LyricsProviders.AppleMusic.searchSongs(
            for: .info(title: "晴天", artist: artist)
        ) { term in
            queriedTerms.append(term)
            return catalogResult
        }

        #expect(songs == catalogResult)
        #expect(queriedTerms == ["晴天"])
    }

    @Test(arguments: [nil, "", "   "] as [String?])
    func applyArtistFilterLeavesSongsUnchangedWhenArtistIsMissingOrBlank(artist: String?) {
        let catalogResult = [
            Self.makeSong(identifier: "1", name: "晴天", artistName: "周杰倫"),
            Self.makeSong(identifier: "2", name: "晴天", artistName: "Other Artist"),
        ]

        let filtered = LyricsProviders.AppleMusic.applyArtistFilter(
            songs: catalogResult,
            artist: artist
        )

        #expect(filtered == catalogResult)
    }

    @Test func primarySearchMatchesArtistAndSkipsFallback() async throws {
        let match = Self.makeSong(identifier: "1", name: "晴天", artistName: "周杰倫")
        let other = Self.makeSong(identifier: "2", name: "晴天", artistName: "Someone Else")
        var queriedTerms: [String] = []

        let songs = try await LyricsProviders.AppleMusic.searchSongs(
            for: .info(title: "晴天", artist: "周杰倫")
        ) { term in
            queriedTerms.append(term)
            return [match, other]
        }

        #expect(songs == [match])
        #expect(queriedTerms == ["晴天"])
    }

    @Test func fallbackRecoversRomanizedAndScriptVariantArtistMatches() async throws {
        let localizedSong = Self.makeSong(identifier: "1", name: "晴天", artistName: "周杰倫")
        var queriedTerms: [String] = []

        let songs = try await LyricsProviders.AppleMusic.searchSongs(
            for: .info(title: "晴天", artist: "Jay Chou")
        ) { term in
            queriedTerms.append(term)
            return [localizedSong]
        }

        #expect(queriedTerms == ["晴天", "晴天 Jay Chou"])
        #expect(songs == [localizedSong])
    }

    @Test func fallbackStillNarrowsToMatchingArtistWhenFallbackContainsOne() async throws {
        let cover = Self.makeSong(identifier: "1", name: "Hello", artistName: "Adele")
        let target = Self.makeSong(identifier: "2", name: "Hello", artistName: "OMFG")
        var queriedTerms: [String] = []

        let songs = try await LyricsProviders.AppleMusic.searchSongs(
            for: .info(title: "Hello", artist: "OMFG")
        ) { term in
            queriedTerms.append(term)
            if term == "Hello" {
                return [cover]
            }
            return [target, cover]
        }

        #expect(queriedTerms == ["Hello", "Hello OMFG"])
        #expect(songs == [target])
    }

    @Test func keywordSearchQueriesOnceWithoutArtistFiltering() async throws {
        let catalogResult = [
            Self.makeSong(identifier: "1", name: "Lemon", artistName: "米津玄師"),
        ]
        var queriedTerms: [String] = []

        let songs = try await LyricsProviders.AppleMusic.searchSongs(
            for: .keyword("Lemon 米津玄師")
        ) { term in
            queriedTerms.append(term)
            return catalogResult
        }

        #expect(queriedTerms == ["Lemon 米津玄師"])
        #expect(songs == catalogResult)
    }
}
