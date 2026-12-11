import Foundation

// MARK: - Lyrics (lrclib.net)

/// Fetches time-synced lyrics from the free lrclib.net API.
actor LyricsService {
    static let shared = LyricsService()

    private var cache: [String: Lyrics] = [:]
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.httpAdditionalHeaders = ["User-Agent": "MusicApp/1.0 (iOS)"]
        return URLSession(configuration: config)
    }()

    func lyrics(for track: Track) async -> Lyrics? {
        if let cached = cache[track.id] { return cached }
        if let local = LocalStore.loadLyrics(for: track.id) {
            cache[track.id] = local
            return local
        }
        guard let raw = await fetchRaw(for: track) else { return nil }
        let lyrics = Self.lyrics(from: raw)
        cache[track.id] = lyrics
        return lyrics
    }

    /// Raw LRC / plain text suitable for saving next to a downloaded file.
    func rawLRC(for track: Track) async -> String? {
        guard let raw = await fetchRaw(for: track) else { return nil }
        return raw.syncedLyrics ?? raw.plainLyrics
    }

    private func fetchRaw(for track: Track) async -> LRCLibRecord? {
        // 1. Exact signature lookup.
        var comps = URLComponents(string: "https://lrclib.net/api/get")!
        comps.queryItems = [
            .init(name: "track_name", value: track.title),
            .init(name: "artist_name", value: track.artist),
            .init(name: "album_name", value: track.album),
            .init(name: "duration", value: "\(Int(track.duration.rounded()))"),
        ]
        if let rec: LRCLibRecord = await request(comps.url!), rec.hasContent {
            return rec
        }
        // 2. Fuzzy search, prefer synced + closest duration.
        comps = URLComponents(string: "https://lrclib.net/api/search")!
        comps.queryItems = [
            .init(name: "track_name", value: Self.cleanTitle(track.title)),
            .init(name: "artist_name", value: track.artist),
        ]
        guard let results: [LRCLibRecord] = await request(comps.url!), !results.isEmpty else { return nil }
        let best = results
            .filter { $0.hasContent }
            .sorted { a, b in
                let sa = (a.syncedLyrics != nil ? 0 : 1000) + abs((a.duration ?? 0) - track.duration)
                let sb = (b.syncedLyrics != nil ? 0 : 1000) + abs((b.duration ?? 0) - track.duration)
                return sa < sb
            }
            .first
        return best
    }

    private func request<T: Decodable>(_ url: URL) async -> T? {
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            return nil
        }
    }

    private static func lyrics(from rec: LRCLibRecord) -> Lyrics {
        Lyrics(synced: LRCParser.parse(rec.syncedLyrics ?? ""),
               plain: rec.plainLyrics,
               instrumental: rec.instrumental ?? false)
    }

    /// "Song (Remastered 2011)" -> "Song"
    static func cleanTitle(_ title: String) -> String {
        var t = title
        for open in ["(", "[", " - "] {
            if let r = t.range(of: open), r.lowerBound > t.startIndex {
                t = String(t[..<r.lowerBound])
            }
        }
        return t.trimmingCharacters(in: .whitespaces)
    }
}

private struct LRCLibRecord: Decodable {
    let duration: Double?
    let instrumental: Bool?
    let plainLyrics: String?
    let syncedLyrics: String?

    var hasContent: Bool {
        !(syncedLyrics ?? "").isEmpty || !(plainLyrics ?? "").isEmpty || instrumental == true
    }
}

enum LRCParser {
    /// Parses "[mm:ss.xx] text" lines (multiple timestamps per line supported).
    static func parse(_ lrc: String) -> [LyricLine] {
        var out: [(Double, String)] = []
        let regex = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#)
        for rawLine in lrc.components(separatedBy: .newlines) {
            let ns = rawLine as NSString
            let matches = regex.matches(in: rawLine, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let text = ns.substring(from: last.range.location + last.range.length)
                .trimmingCharacters(in: .whitespaces)
            for m in matches {
                let min = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let sec = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
                out.append((min * 60 + sec, text))
            }
        }
        return out.sorted { $0.0 < $1.0 }
            .enumerated()
            .map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
    }
}

// MARK: - High-res artwork (iTunes Search API)

/// Upgrades artwork to Apple's high-resolution cover when one matches; falls back to Deezer's 1000px cover.
actor ArtworkService {
    static let shared = ArtworkService()
    private var cache: [String: URL] = [:]

    func bestArtworkURL(for track: Track) async -> URL? {
        if let hit = cache[track.id] { return hit }
        var comps = URLComponents(string: "https://itunes.apple.com/search")!
        comps.queryItems = [
            .init(name: "term", value: "\(track.artist) \(LyricsService.cleanTitle(track.title))"),
            .init(name: "entity", value: "song"),
            .init(name: "limit", value: "5"),
        ]
        struct Resp: Decodable {
            struct R: Decodable { let artistName: String?; let collectionName: String?; let artworkUrl100: String? }
            let results: [R]
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: comps.url!)
            let resp = try JSONDecoder().decode(Resp.self, from: data)
            let artistKey = track.artist.lowercased()
            let match = resp.results.first { ($0.artistName ?? "").lowercased().contains(artistKey) }
                ?? resp.results.first { artistKey.contains(($0.artistName ?? "~").lowercased()) }
            if let art = match?.artworkUrl100?.replacingOccurrences(of: "100x100bb", with: "1400x1400bb"),
               let url = URL(string: art) {
                cache[track.id] = url
                return url
            }
        } catch {}
        return track.artworkURL
    }
}
