import Foundation

/// Thin client for the public, key-less Deezer catalog API (metadata + artwork only).
struct DeezerAPI: Sendable {
    static let shared = DeezerAPI()

    private let base = URL(string: "https://api.deezer.com")!
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .useProtocolCachePolicy
        return URLSession(configuration: config)
    }()

    // MARK: Public endpoints

    func searchTracks(_ query: String, limit: Int = 40) async throws -> [Track] {
        let page: Page<DZTrack> = try await get("search", ["q": query, "limit": "\(limit)"])
        return page.data.map { $0.track() }
    }

    func searchAlbums(_ query: String, limit: Int = 40) async throws -> [Album] {
        let page: Page<DZAlbum> = try await get("search/album", ["q": query, "limit": "\(limit)"])
        return page.data.map { $0.album() }
    }

    func searchArtists(_ query: String, limit: Int = 40) async throws -> [Artist] {
        let page: Page<DZArtist> = try await get("search/artist", ["q": query, "limit": "\(limit)"])
        return page.data.map { $0.artist() }
    }

    func chartTracks(limit: Int = 50) async throws -> [Track] {
        let page: Page<DZTrack> = try await get("chart/0/tracks", ["limit": "\(limit)"])
        return page.data.map { $0.track() }
    }

    func chartAlbums(limit: Int = 25) async throws -> [Album] {
        let page: Page<DZAlbum> = try await get("chart/0/albums", ["limit": "\(limit)"])
        return page.data.map { $0.album() }
    }

    func genres() async throws -> [Genre] {
        let page: Page<DZGenre> = try await get("genre", [:])
        return page.data.filter { $0.id != 0 }.map {
            Genre(id: $0.id, name: $0.name, pictureURL: ($0.picture_big ?? $0.picture_medium).flatMap(URL.init(string:)))
        }
    }

    func genreChartTracks(_ genreID: Int, limit: Int = 50) async throws -> [Track] {
        let page: Page<DZTrack> = try await get("chart/\(genreID)/tracks", ["limit": "\(limit)"])
        return page.data.map { $0.track() }
    }

    func genreChartAlbums(_ genreID: Int, limit: Int = 20) async throws -> [Album] {
        let page: Page<DZAlbum> = try await get("chart/\(genreID)/albums", ["limit": "\(limit)"])
        return page.data.map { $0.album() }
    }

    /// Album with its full track list.
    func album(_ id: Int) async throws -> (Album, [Track]) {
        let dz: DZAlbum = try await get("album/\(id)", [:])
        let album = dz.album()
        let tracks = (dz.tracks?.data ?? []).map { $0.track(fallbackAlbum: dz) }
        return (album, tracks)
    }

    func artist(_ id: Int) async throws -> Artist {
        let dz: DZArtist = try await get("artist/\(id)", [:])
        return dz.artist()
    }

    func artistTopTracks(_ id: Int, limit: Int = 25) async throws -> [Track] {
        let page: Page<DZTrack> = try await get("artist/\(id)/top", ["limit": "\(limit)"])
        return page.data.map { $0.track() }
    }

    /// Artists Deezer considers similar to this one.
    func relatedArtists(_ id: Int, limit: Int = 12) async throws -> [Artist] {
        let page: Page<DZArtist> = try await get("artist/\(id)/related", ["limit": "\(limit)"])
        return page.data.map { $0.artist() }
    }

    /// A radio mix seeded by this artist (their songs plus similar artists').
    func artistRadio(_ id: Int, limit: Int = 25) async throws -> [Track] {
        let page: Page<DZTrack> = try await get("artist/\(id)/radio", ["limit": "\(limit)"])
        return page.data.map { $0.track() }
    }

    func artistAlbums(_ id: Int, limit: Int = 50) async throws -> [Album] {
        let page: Page<DZAlbum> = try await get("artist/\(id)/albums", ["limit": "\(limit)"])
        return page.data.map { album in
            var a = album.album()
            if a.artist.isEmpty { a.artistID = id }
            return a
        }
    }

    /// Exact catalog lookup by ISRC (International Standard Recording Code).
    func track(isrc: String) async throws -> Track {
        let dz: DZTrack = try await get("track/isrc:\(isrc)", [:])
        return dz.track()
    }

    /// Advanced search ("track:"…" artist:"…""), used to match songs that come from other services.
    func searchTracks(title: String, artist: String, limit: Int = 10) async throws -> [Track] {
        func clean(_ s: String) -> String { s.replacingOccurrences(of: "\"", with: " ") }
        let q = "track:\"\(clean(title))\" artist:\"\(clean(artist))\""
        return try await searchTracks(q, limit: limit)
    }

    // MARK: Plumbing

    private func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var attempt = 0
        while true {
            let (data, response) = try await session.data(from: comps.url!)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            if let err = try? JSONDecoder().decode(DZErrorEnvelope.self, from: data), let e = err.error {
                // Code 4 = "Quota limit exceeded" (50 requests / 5 s). Back off and retry.
                if e.code == 4, attempt < 4 {
                    attempt += 1
                    try await Task.sleep(nanoseconds: UInt64(attempt) * 1_200_000_000)
                    continue
                }
                throw NSError(domain: "Deezer", code: e.code ?? -1,
                              userInfo: [NSLocalizedDescriptionKey: e.message ?? "Deezer error"])
            }
            return try JSONDecoder().decode(T.self, from: data)
        }
    }
}

// MARK: - DTOs

private struct Page<T: Decodable>: Decodable {
    let data: [T]
}

private struct DZErrorEnvelope: Decodable {
    struct E: Decodable { let type: String?; let message: String?; let code: Int? }
    let error: E?
}

private struct DZGenre: Decodable {
    let id: Int
    let name: String
    let picture_medium: String?
    let picture_big: String?
}

private struct DZArtistRef: Decodable {
    let id: Int
    let name: String
    let picture_small: String?
    let picture_xl: String?
}

private struct DZAlbumRef: Decodable {
    let id: Int
    let title: String
    let cover_small: String?
    let cover_medium: String?
    let cover_xl: String?
}

private struct DZTrack: Decodable {
    let id: Int
    let title: String
    let duration: Double?
    let explicit_lyrics: Bool?
    let artist: DZArtistRef?
    let album: DZAlbumRef?

    func track(fallbackAlbum: DZAlbum? = nil) -> Track {
        let albumTitle = album?.title ?? fallbackAlbum?.title ?? ""
        let xl = album?.cover_xl ?? fallbackAlbum?.cover_xl
        let small = album?.cover_medium ?? album?.cover_small ?? fallbackAlbum?.cover_medium
        return Track(
            id: "dz-\(id)",
            title: title,
            artist: artist?.name ?? fallbackAlbum?.artist?.name ?? "Unknown Artist",
            album: albumTitle,
            artistID: artist?.id ?? fallbackAlbum?.artist?.id,
            albumID: album?.id ?? fallbackAlbum?.id,
            duration: duration ?? 0,
            artworkURL: xl.flatMap(URL.init(string:)),
            artworkSmallURL: small.flatMap(URL.init(string:)),
            explicit: explicit_lyrics ?? false
        )
    }
}

private struct DZAlbum: Decodable {
    struct Tracks: Decodable { let data: [DZTrack] }
    let id: Int
    let title: String
    let cover_small: String?
    let cover_medium: String?
    let cover_xl: String?
    let nb_tracks: Int?
    let release_date: String?
    let artist: DZArtistRef?
    let tracks: Tracks?

    func album() -> Album {
        Album(
            id: id,
            title: title,
            artist: artist?.name ?? "",
            artistID: artist?.id,
            coverURL: cover_xl.flatMap(URL.init(string:)),
            coverSmallURL: (cover_medium ?? cover_small).flatMap(URL.init(string:)),
            trackCount: nb_tracks,
            releaseDate: release_date
        )
    }
}

private struct DZArtist: Decodable {
    let id: Int
    let name: String
    let picture_medium: String?
    let picture_xl: String?
    let nb_fan: Int?

    func artist() -> Artist {
        Artist(
            id: id,
            name: name,
            pictureURL: picture_xl.flatMap(URL.init(string:)),
            pictureSmallURL: picture_medium.flatMap(URL.init(string:)),
            fanCount: nb_fan
        )
    }
}
