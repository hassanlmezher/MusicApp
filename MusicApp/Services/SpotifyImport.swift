import Foundation
import Security

// MARK: - Models

/// A song as listed in a Spotify playlist, before it is matched to the app's catalog.
struct SpotifyTrack: Sendable, Hashable {
    /// Base-62 Spotify track id.
    let id: String
    let title: String
    let artists: [String]
    /// Duration in seconds.
    let duration: Double
    let explicit: Bool
    /// Only available through the official Web API.
    let isrc: String?

    var primaryArtist: String { artists.first ?? "" }
}

struct SpotifyPlaylist: Sendable {
    let id: String
    let name: String
    let owner: String?
    let tracks: [SpotifyTrack]
    /// True when the list came from the public embed page, which lists at most 100 songs.
    let mayBeTruncated: Bool
    /// Shown to the user, e.g. when saved API keys were rejected and the public page was used instead.
    var notice: String?
}

enum SpotifyImportError: LocalizedError {
    case invalidLink
    case notFound
    case unreadable
    case empty
    case badCredentials

    var errorDescription: String? {
        switch self {
        case .invalidLink: return "That doesn't look like a Spotify playlist link. Copy it from Spotify with Share → Copy link."
        case .notFound: return "Playlist not found. Make sure it's public."
        case .unreadable: return "Couldn't read this playlist from Spotify. Try again in a moment."
        case .empty: return "This playlist has no songs."
        case .badCredentials: return "Spotify rejected the Client ID / Client Secret."
        }
    }
}

// MARK: - Spotify API keys (optional, stored in the Keychain)

/// The user's own Spotify developer app keys. Optional: they unlock playlists longer than 100 songs
/// and exact ISRC matching through the official Web API.
struct SpotifyCredentials: Codable, Sendable, Equatable {
    var clientID: String
    var clientSecret: String

    private static let service = "com.musicapp.player.spotify"
    private static let account = "credentials"

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func load() -> SpotifyCredentials? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let creds = try? JSONDecoder().decode(SpotifyCredentials.self, from: data),
              !creds.clientID.isEmpty, !creds.clientSecret.isEmpty else { return nil }
        return creds
    }

    static func save(_ creds: SpotifyCredentials) {
        guard let data = try? JSONEncoder().encode(creds) else { return }
        SecItemDelete(baseQuery as CFDictionary)
        var query = baseQuery
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    static func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

// MARK: - Reading playlists

/// Reads public Spotify playlists.
///
/// * With the user's own developer keys: the official Web API (every song, plus ISRC codes).
/// * Without keys, or when the API refuses: the public embed page (first 100 songs).
actor SpotifyService {
    static let shared = SpotifyService()
    static let embedLimit = 100

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()
    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    private var token: (clientID: String, value: String, expires: Date)?

    func playlist(from input: String) async throws -> SpotifyPlaylist {
        let id = try await resolveID(from: input)
        var notice: String?
        if let creds = SpotifyCredentials.load() {
            do {
                return try await apiPlaylist(id, creds)
            } catch SpotifyImportError.badCredentials {
                notice = "Spotify rejected your API keys, so only the first \(Self.embedLimit) songs could be read."
            } catch SpotifyImportError.notFound {
                // Spotify-made playlists are not served to developer apps; the public page still works.
            } catch {
                notice = "Spotify's API didn't answer, so only the first \(Self.embedLimit) songs could be read."
            }
        }
        var result = try await embedPlaylist(id)
        result.notice = notice
        return result
    }

    // MARK: Links

    /// Accepts open.spotify.com links (with or without /intl-xx/ and ?si=), spotify:playlist: URIs,
    /// bare ids, and spotify.link short links. Extra text around the link is ignored.
    func resolveID(from input: String) async throws -> String {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = Self.playlistID(in: text) { return id }
        if text.range(of: #"^[A-Za-z0-9]{22}$"#, options: .regularExpression) != nil { return text }

        // Short share links redirect to the full open.spotify.com URL.
        guard let url = Self.firstURL(in: text), (url.host ?? "").lowercased().contains("spotify") else {
            throw SpotifyImportError.invalidLink
        }
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        if let final = response.url?.absoluteString, let id = Self.playlistID(in: final) { return id }
        if let html = String(data: data, encoding: .utf8), let id = Self.playlistID(in: html) { return id }
        throw SpotifyImportError.invalidLink
    }

    static func playlistID(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"playlist[:/]([A-Za-z0-9]{22})"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func firstURL(in text: String) -> URL? {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        return detector?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.url
    }

    // MARK: Public embed page

    private func embedPlaylist(_ id: String) async throws -> SpotifyPlaylist {
        var request = URLRequest(url: URL(string: "https://open.spotify.com/embed/playlist/\(id)")!)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 404 { throw SpotifyImportError.notFound }
        guard let html = String(data: data, encoding: .utf8),
              let root = Self.nextData(in: html),
              let entity = Self.value(in: root, at: ["props", "pageProps", "state", "data", "entity"]) as? [String: Any]
        else { throw SpotifyImportError.unreadable }

        let tracks = (entity["trackList"] as? [[String: Any]] ?? []).compactMap { item -> SpotifyTrack? in
            if let type = item["entityType"] as? String, type != "track" { return nil } // podcast episodes
            guard let uri = item["uri"] as? String, let title = item["title"] as? String else { return nil }
            let subtitle = item["subtitle"] as? String ?? ""
            // Artists are joined with ",<no-break space>", so names like "Tyler, The Creator" stay whole.
            let artists = subtitle.components(separatedBy: ",\u{00A0}")
                .map { $0.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let ms = (item["duration"] as? NSNumber)?.doubleValue ?? 0
            return SpotifyTrack(id: uri.components(separatedBy: ":").last ?? uri,
                                title: title,
                                artists: artists,
                                duration: ms / 1000,
                                explicit: item["isExplicit"] as? Bool ?? false,
                                isrc: nil)
        }
        guard !tracks.isEmpty else { throw SpotifyImportError.empty }
        let name = (entity["name"] as? String) ?? (entity["title"] as? String) ?? "Spotify Playlist"
        return SpotifyPlaylist(id: id, name: name, owner: entity["subtitle"] as? String,
                               tracks: tracks, mayBeTruncated: tracks.count >= Self.embedLimit)
    }

    private static func nextData(in html: String) -> [String: Any]? {
        guard let marker = html.range(of: "id=\"__NEXT_DATA__\""),
              let open = html.range(of: ">", range: marker.upperBound..<html.endIndex),
              let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex)
        else { return nil }
        let json = Data(html[open.upperBound..<close.lowerBound].utf8)
        return (try? JSONSerialization.jsonObject(with: json)) as? [String: Any]
    }

    private static func value(in root: [String: Any], at path: [String]) -> Any? {
        var node: Any? = root
        for key in path { node = (node as? [String: Any])?[key] }
        return node
    }

    // MARK: Official Web API (client-credentials flow, user's own keys)

    private func accessToken(_ creds: SpotifyCredentials) async throws -> String {
        if let t = token, t.clientID == creds.clientID, t.expires > Date().addingTimeInterval(60) { return t.value }
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let basic = Data("\(creds.clientID):\(creds.clientSecret)".utf8).base64EncodedString()
        request.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
        request.httpBody = Data("grant_type=client_credentials".utf8)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200,
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let value = obj["access_token"] as? String else {
            throw (400..<500).contains(status) ? SpotifyImportError.badCredentials : SpotifyImportError.unreadable
        }
        let lifetime = (obj["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        token = (creds.clientID, value, Date().addingTimeInterval(lifetime))
        return value
    }

    private func apiGet(_ urlString: String, token: String) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else { throw SpotifyImportError.unreadable }
        var attempt = 0
        while true {
            var request = URLRequest(url: url)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            switch http?.statusCode ?? 0 {
            case 200:
                guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                    throw SpotifyImportError.unreadable
                }
                return obj
            case 429 where attempt < 3:
                attempt += 1
                let wait = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 2
                try await Task.sleep(nanoseconds: UInt64(min(wait, 10) * 1_000_000_000))
            case 401:
                self.token = nil
                throw SpotifyImportError.badCredentials
            case 403, 404:
                throw SpotifyImportError.notFound
            default:
                throw SpotifyImportError.unreadable
            }
        }
    }

    private func apiPlaylist(_ id: String, _ creds: SpotifyCredentials) async throws -> SpotifyPlaylist {
        let token = try await accessToken(creds)
        let meta = try await apiGet("https://api.spotify.com/v1/playlists/\(id)?fields=name,owner(display_name)", token: token)

        // Spotify is moving playlist contents from /tracks to /items; try the new path first.
        var next: String?
        var tracks: [SpotifyTrack] = []
        for path in ["items", "tracks"] {
            do {
                let first = try await apiGet("https://api.spotify.com/v1/playlists/\(id)/\(path)?limit=100", token: token)
                tracks = Self.parseItems(first)
                next = first["next"] as? String
                break
            } catch SpotifyImportError.notFound where path == "items" {
                continue
            }
        }
        while let url = next, tracks.count < 20_000 {
            let page = try await apiGet(url, token: token)
            tracks += Self.parseItems(page)
            next = page["next"] as? String
        }
        guard !tracks.isEmpty else { throw SpotifyImportError.empty }
        return SpotifyPlaylist(id: id,
                               name: meta["name"] as? String ?? "Spotify Playlist",
                               owner: (meta["owner"] as? [String: Any])?["display_name"] as? String,
                               tracks: tracks,
                               mayBeTruncated: false)
    }

    private static func parseItems(_ page: [String: Any]) -> [SpotifyTrack] {
        (page["items"] as? [[String: Any]] ?? []).compactMap { item -> SpotifyTrack? in
            guard let t = (item["track"] ?? item["item"]) as? [String: Any],
                  (t["type"] as? String ?? "track") == "track",
                  let title = t["name"] as? String, !title.isEmpty else { return nil }
            let artists = (t["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            // Local files have no Spotify id: derive a stable one from the metadata.
            let id = (t["id"] as? String)
                ?? "local-" + "\(artists.first ?? "")-\(title)".lowercased().filter { $0.isLetter || $0.isNumber }
            return SpotifyTrack(id: id,
                                title: title,
                                artists: artists,
                                duration: ((t["duration_ms"] as? NSNumber)?.doubleValue ?? 0) / 1000,
                                explicit: t["explicit"] as? Bool ?? false,
                                isrc: (t["external_ids"] as? [String: Any])?["isrc"] as? String)
        }
    }
}

// MARK: - Matching to the app's catalog

/// Turns Spotify songs into catalog `Track`s, so imported songs follow the same rules as songs found
/// in Search: Deezer metadata and artwork, YouTube audio matching, offline downloads and lyrics.
enum SpotifyMatcher {
    struct Result: Sendable {
        let track: Track
        /// False when no catalog entry was found and the song was kept with Spotify's own metadata.
        let matched: Bool
    }

    static func match(_ song: SpotifyTrack) async -> Result {
        let api = DeezerAPI.shared

        // 1. Exact recording code (only when the Web API was used).
        if let isrc = song.isrc, let hit = try? await api.track(isrc: isrc),
           song.duration <= 0 || hit.duration <= 0 || abs(hit.duration - song.duration) < 15 {
            return Result(track: hit, matched: true)
        }

        // 2. Field search, then a looser free-text search.
        let core = LyricsService.cleanTitle(song.title)
        let fielded = (try? await api.searchTracks(title: core, artist: song.primaryArtist)) ?? []
        if let hit = best(of: fielded, for: song) { return Result(track: hit, matched: true) }
        let loose = (try? await api.searchTracks("\(song.primaryArtist) \(core)", limit: 15)) ?? []
        if let hit = best(of: loose, for: song) { return Result(track: hit, matched: true) }

        // 3. Keep the song anyway: audio matching only needs title, artist and duration.
        return Result(track: await fallback(for: song), matched: false)
    }

    private static let versionWords = ["remix", "live", "acoustic", "instrumental", "remaster", "edit", "version", "mix", "sped up", "slowed"]

    static func best(of candidates: [Track], for song: SpotifyTrack) -> Track? {
        candidates
            .compactMap { c in score(c, for: song).map { (c, $0) } }
            .filter { $0.1 <= 25 }
            .min { $0.1 < $1.1 }?.0
    }

    /// Lower is better; nil means "not the same song".
    static func score(_ candidate: Track, for song: SpotifyTrack) -> Double? {
        let wantFull = normalize(song.title)
        let gotFull = normalize(candidate.title)
        var wantCore = normalize(LyricsService.cleanTitle(song.title))
        var gotCore = normalize(LyricsService.cleanTitle(candidate.title))
        if wantCore.isEmpty { wantCore = wantFull }
        if gotCore.isEmpty { gotCore = gotFull }
        guard !wantCore.isEmpty, !gotCore.isEmpty else { return nil }

        var s = 0.0
        if wantFull == gotFull {
            // identical
        } else if wantCore == gotCore {
            s += 4
        } else if gotCore.contains(wantCore) || wantCore.contains(gotCore) {
            s += 12
        } else {
            return nil
        }

        // Remix / live / acoustic versions must agree.
        let wantLower = song.title.lowercased(), gotLower = candidate.title.lowercased()
        for word in versionWords where wantLower.contains(word) != gotLower.contains(word) { s += 8 }

        let got = normalize(candidate.artist)
        let artists = song.artists.map(normalize).filter { !$0.isEmpty }
        if !artists.isEmpty, !got.isEmpty,
           !artists.contains(where: { $0 == got || $0.contains(got) || got.contains($0) }) {
            s += 18
        }

        if song.duration > 0, candidate.duration > 0 {
            let diff = abs(song.duration - candidate.duration)
            if diff > 20 { return nil }
            s += diff * 0.75
        }
        return s
    }

    /// Lowercased, accents removed, only letters and digits (keeps non-Latin scripts).
    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }

    private static func fallback(for song: SpotifyTrack) async -> Track {
        var track = Track(id: "sp-\(song.id)",
                          title: song.title,
                          artist: song.primaryArtist.isEmpty ? "Unknown Artist" : song.primaryArtist,
                          album: "",
                          duration: song.duration,
                          artworkURL: nil,
                          artworkSmallURL: nil,
                          explicit: song.explicit)
        if let art = await ArtworkService.shared.bestArtworkURL(for: track) {
            track.artworkURL = art
            track.artworkSmallURL = URL(string: art.absoluteString.replacingOccurrences(of: "1400x1400bb", with: "300x300bb"))
        }
        return track
    }
}
