import Foundation
import os
import LyricsCore

// MARK: - Apple Music Lyrics Provider

/// Fetches word-timed (syllable) lyrics from Apple Music via the internal
/// amp-api.
///
/// The syllable-lyrics endpoint is NOT part of the public MusicKit catalog
/// API — it only responds to a request that carries both a `media-user-token`
/// (proving the active subscription) and the web player's `AMPWebPlay`
/// developer token. `MusicDataRequest` returns HTML/401 on this path.
/// Catalog search and `/v1/me/storefront` accept the same auth, so this
/// provider depends only on `AppleMusicSession`; the MusicKit-backed
/// `AppleMusicCatalog` is reserved for the no-token Route B (name recovery).
@available(macOS 12.0, *)
extension LyricsProviders {

    /// Options injected at construction time, the same shape as
    /// `MusixmatchOptions` — every Apple Music credential the provider
    /// needs is passed in here. No global session, no `UserDefaults`
    /// reach-through inside the provider.
    public struct AppleMusicOptions: LyricsProviderOptions {
        /// The `media-user-token` the amp-api requires (pasted by the
        /// user once in preferences). When `nil` the provider reports
        /// itself as unauthorized.
        public var mediaUserToken: String?
        /// Pinned storefront, e.g. `"cn"`, `"us"`, `"jp"`. When `nil` the
        /// provider falls back to `/v1/me/storefront`.
        public var storefrontOverride: String?
        /// Pinned TTML language tag, e.g. `"zh-Hans"`, `"zh-hans-cn"`.
        /// When `nil` the provider uses `Locale.preferredLanguages`.
        public var languageOverride: String?

        public init() {}

        public init(
            mediaUserToken: String? = nil,
            storefrontOverride: String? = nil,
            languageOverride: String? = nil
        ) {
            self.mediaUserToken = mediaUserToken
            self.storefrontOverride = storefrontOverride
            self.languageOverride = languageOverride
        }
    }

    final class AppleMusic {
        let httpClient: HTTPClient
        let options: AppleMusicOptions
        let session: AppleMusicSession

        init(
            options: AppleMusicOptions = .init(),
            httpClient: HTTPClient = URLSessionHTTPClient.shared
        ) {
            self.httpClient = httpClient
            self.options = options
            self.session = AppleMusicSession(
                mediaUserToken: options.mediaUserToken,
                storefrontOverride: options.storefrontOverride,
                languageOverride: options.languageOverride
            )
        }
    }
}

// MARK: - _LyricsProvider

@available(macOS 12.0, *)
extension LyricsProviders.AppleMusic: _LyricsProvider {
    struct LyricsToken: Sendable {
        let song: AppleMusicCatalogSong
    }

    static let service: String = "Apple Music"

    var isAuthorized: Bool { get async { await session.isAuthorized() } }

    func search(for request: LyricsSearchRequest) async throws -> [LyricsToken] {
        let storefront = try await resolveStorefront()
        let songs = try await Self.searchSongs(for: request.searchTerm) { term in
            try await self.catalogSearch(term: term, storefront: storefront)
        }
        return songs.map { LyricsToken(song: $0) }
    }

    static func searchSongs(
        for searchTerm: LyricsSearchRequest.SearchTerm,
        catalogSearch: (String) async throws -> [AppleMusicCatalogSong]
    ) async throws -> [AppleMusicCatalogSong] {
        let primaryTerm: String
        let filterArtist: String?
        let fallbackKeyword: String?
        switch searchTerm {
        case .keyword(let keyword):
            primaryTerm = keyword
            filterArtist = nil
            fallbackKeyword = nil
        case .info(let title, let artist):
            primaryTerm = title
            let trimmedArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedArtist.isEmpty {
                filterArtist = nil
                fallbackKeyword = nil
            } else {
                filterArtist = trimmedArtist.lowercased()
                fallbackKeyword = "\(title) \(trimmedArtist)"
            }
        }

        let primarySongs = try await catalogSearch(primaryTerm)
        let filteredPrimary = applyArtistFilter(songs: primarySongs, artist: filterArtist)
        if !filteredPrimary.isEmpty || fallbackKeyword == nil {
            return filteredPrimary
        }

        // Title-only + artist filter sometimes yields nothing (either the artist
        // was outside the title-only top 10, or the artist is romanized /
        // stored in a different script). Apple Music's own search engine matches
        // title + artist together, so fall back to a combined keyword search:
        // prefer songs that match the artist filter when any do, and otherwise
        // keep Apple Music's combined results for downstream ranking.
        let fallbackSongs = try await catalogSearch(fallbackKeyword!)
        let filteredFallback = applyArtistFilter(songs: fallbackSongs, artist: filterArtist)
        return filteredFallback.isEmpty ? fallbackSongs : filteredFallback
    }

    func fetch(with token: LyricsToken) async throws -> Lyrics {
        let storefront = try await resolveStorefront()
        let songID = token.song.id

        // Apple Music requires `&l=<lang>` to include translations in the TTML
        // response. Without it, `<translations/>` is always empty.
        let language = await resolveLanguage()
        let path = "/v1/catalog/\(storefront)/songs/\(songID)/syllable-lyrics"
            + "?l=\(language)&extend=ttmlLocalizations"

        let data: Data
        do {
            data = try await session.musicAPI(path)
        } catch {
            throw LyricsProviderError.processingFailed(
                reason: "Apple Music amp-api request failed: \(error.localizedDescription)",
            )
        }

        let response: TTMLLyricsResponse
        do {
            let wrapper = try JSONDecoder().decode(MusicKitWrapper<TTMLLyricsResponse>.self, from: data)
            response = wrapper.unwrapped
        } catch {
            throw LyricsProviderError.processingFailed(
                reason: "Failed to decode TTML response: \(error.localizedDescription)",
            )
        }

        guard let ttml = response.data.first?.attributes.ttmlLocalizations, !ttml.isEmpty else {
            throw LyricsProviderError.processingFailed(
                reason: "No syllable lyrics available for this track.",
            )
        }

        guard let lyrics = Lyrics(ttmlContent: ttml) else {
            throw LyricsProviderError.processingFailed(
                reason: "Failed to parse TTML lyrics for track \(songID)",
            )
        }

        // Reject if no line has any timing data — the TTML envelope existed
        // but its content was empty/garbled.
        let hasLinesWithTime = lyrics.lines.contains { line in
            line.position != 0 || line.attachments.timetag != nil
        }
        guard hasLinesWithTime else {
            throw LyricsProviderError.processingFailed(
                reason: "No syllable lyrics available for this track.",
            )
        }

        lyrics.applyMetadata(
            title: token.song.name,
            artist: token.song.artistName,
            album: token.song.albumName,
            length: token.song.durationInMillis.map { Double($0) / 1000.0 },
            serviceToken: token.song.id,
        )

        return lyrics
    }

    // MARK: - Helpers

    /// Resolve the storefront via override or `/v1/me/storefront`.
    private func resolveStorefront() async throws -> String {
        if let override = options.storefrontOverride, !override.isEmpty {
            return override
        }
        let data = try await session.musicAPI("/v1/me/storefront")
        guard let id = AppleMusicStorefrontResponse.storefrontIdentifier(in: data) else {
            throw AppleMusicError.unexpectedResponse
        }
        return id
    }

    /// Override or `Locale.preferredLanguages` first entry, capped to 5 chars.
    private func resolveLanguage() async -> String {
        if let override = options.languageOverride, !override.isEmpty {
            return override
        }
        return Locale.preferredLanguages.first.flatMap { String($0.prefix(5)) }
            ?? "zh-Hans"
    }

    /// Catalog search via amp-api (Route A transport). Manually URL-encodes
    /// the term so characters like `&`, `+`, `#` cannot break the path the
    /// web player passes to `music.api.music()`.
    private func catalogSearch(term: String, storefront: String)
        async throws -> [AppleMusicCatalogSong] {
        let encoded = term.addingPercentEncoding(
            withAllowedCharacters: {
                var characters = CharacterSet.urlQueryAllowed
                characters.remove(charactersIn: "&$+,\n#")
                return characters
            }(),
        ) ?? term
        let path = "/v1/catalog/\(storefront)/search?term=\(encoded)&types=songs&limit=10"
        let data = try await session.musicAPI(path)
        let wrapper = try JSONDecoder().decode(MusicKitWrapper<SearchResponse>.self, from: data)
        return (wrapper.unwrapped.results.songs?.data ?? []).map(\.flattened)
    }

    /// Keep only songs whose `artistName` overlaps with the requested artist.
    /// `contains` in both directions tolerates "artist A, artist B" and
    /// "artist A (feat. X)" variations.
    static func applyArtistFilter(songs: [AppleMusicCatalogSong], artist: String?)
        -> [AppleMusicCatalogSong] {
        guard let artist = artist?.trimmingCharacters(in: .whitespacesAndNewlines),
              !artist.isEmpty else {
            return songs
        }
        let normalizedArtist = artist.lowercased()
        return songs.filter {
            let candidate = $0.artistName.lowercased()
            return candidate.contains(normalizedArtist) || normalizedArtist.contains(candidate)
        }
    }
}

// MARK: - amp-api wire models

/// `music.api.music(path)` may return either `{ "data": <payload> }` or the
/// raw payload itself, depending on which response shape the web player
/// happens to surface. Decode tolerantly by trying both.
private struct MusicKitWrapper<Payload: Decodable>: Decodable {
    let unwrapped: Payload

    private enum CodingKeys: String, CodingKey {
        case data
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self),
           let payload = try? container.decode(Payload.self, forKey: .data) {
            self.unwrapped = payload
        } else {
            self.unwrapped = try Payload(from: decoder)
        }
    }
}

/// `/v1/me/storefront`'s answer, read by both the provider and the
/// authorization probe.
enum AppleMusicStorefrontResponse {
    /// The first storefront identifier in `body`, such as `"jp"`, or `nil`
    /// when the body carries none.
    static func storefrontIdentifier(in body: Data) -> String? {
        guard let wrapper = try? JSONDecoder().decode(MusicKitWrapper<Payload>.self, from: body) else {
            return nil
        }
        return wrapper.unwrapped.data.first?.id
    }

    private struct Payload: Decodable {
        let data: [Storefront]

        struct Storefront: Decodable {
            let id: String
        }
    }
}

private struct SearchResponse: Decodable {
    let results: Results

    struct Results: Decodable {
        let songs: SongList?

        struct SongList: Decodable {
            let data: [CatalogSongResource]
        }
    }
}

private struct CatalogSongResource: Decodable {
    let id: String
    let attributes: Attributes

    struct Attributes: Decodable {
        let name: String
        let artistName: String
        let albumName: String?
        let isrc: String?
        let durationInMillis: Int?
    }

    var flattened: AppleMusicCatalogSong {
        AppleMusicCatalogSong(
            id: id,
            name: attributes.name,
            artistName: attributes.artistName,
            albumName: attributes.albumName,
            isrc: attributes.isrc,
            durationInMillis: attributes.durationInMillis,
        )
    }
}

private struct TTMLLyricsResponse: Decodable {
    let data: [Item]

    struct Item: Decodable {
        let attributes: Attributes

        struct Attributes: Decodable {
            let ttmlLocalizations: String
        }
    }
}
