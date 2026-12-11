import Foundation
import YouTubeKit

enum ResolverError: LocalizedError {
    case noMatch
    case noAudioStream

    var errorDescription: String? {
        switch self {
        case .noMatch: return "Couldn't find a matching audio source for this song."
        case .noAudioStream: return "No playable audio stream was found."
        }
    }
}

struct ResolvedStream: Sendable {
    let videoID: String
    let url: URL
    let bitrate: Int?
}

/// Matches catalog metadata (title + artist + duration) to a YouTube upload and
/// extracts its highest-bitrate audio-only M4A stream entirely on-device via YouTubeKit.
actor StreamResolver {
    static let shared = StreamResolver()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    private var videoIDCache: [String: String]
    private var streamCache: [String: (ResolvedStream, Date)] = [:]
    private static let cacheKey = "resolver.videoIDs"

    init() {
        videoIDCache = (UserDefaults.standard.dictionary(forKey: Self.cacheKey) as? [String: String]) ?? [:]
    }

    // MARK: Public

    func resolve(_ track: Track) async throws -> ResolvedStream {
        // Stream URLs from googlevideo expire after ~6h; reuse for 1h.
        if let entry = streamCache[track.id], Date().timeIntervalSince(entry.1) < 3600 {
            return entry.0
        }
        let videoID = try await videoID(for: track)
        do {
            let stream = try await extract(videoID: videoID)
            streamCache[track.id] = (stream, Date())
            return stream
        } catch {
            // Cached mapping may point to a removed video: search again once.
            guard videoIDCache[track.id] != nil else { throw error }
            forget(track)
            let fresh = try await self.videoID(for: track)
            let stream = try await extract(videoID: fresh)
            streamCache[track.id] = (stream, Date())
            return stream
        }
    }

    func forget(_ track: Track) {
        videoIDCache[track.id] = nil
        streamCache[track.id] = nil
        UserDefaults.standard.set(videoIDCache, forKey: Self.cacheKey)
    }

    // MARK: Extraction

    private func extract(videoID: String) async throws -> ResolvedStream {
        // `.local` runs the signature/n-param solver on device (JavaScriptCore).
        // `.remote` is YouTubeKit's optional fallback service, only tried if local extraction fails.
        let youtube = YouTube(videoID: videoID, methods: [.local, .remote])
        let streams = try await youtube.streams
        let audio = streams.filterAudioOnly()
        let best = audio.filter { $0.fileExtension == .m4a }.highestAudioBitrateStream()
            ?? audio.filter { $0.isNativelyPlayable }.highestAudioBitrateStream()
        guard let stream = best else { throw ResolverError.noAudioStream }
        try? await stream.waitUntilAvailable()
        return ResolvedStream(videoID: videoID, url: stream.url, bitrate: stream.bitrate)
    }

    // MARK: Matching

    private func videoID(for track: Track) async throws -> String {
        if let cached = videoIDCache[track.id] { return cached }
        let candidates = try await search("\(track.artist) - \(track.title)")
        guard let best = pickBest(candidates, for: track) else { throw ResolverError.noMatch }
        videoIDCache[track.id] = best.id
        UserDefaults.standard.set(videoIDCache, forKey: Self.cacheKey)
        return best.id
    }

    struct Candidate {
        let id: String
        let title: String
        let channel: String
        let duration: Double?
    }

    private func pickBest(_ candidates: [Candidate], for track: Track) -> Candidate? {
        let wantedTitle = track.title.lowercased()
        let artist = track.artist.lowercased()
        let badWords = ["live", "cover", "karaoke", "instrumental", "remix", "slowed", "sped up",
                        "nightcore", "8d", "reverb", "acoustic", "reaction", "tutorial", "lesson", "1 hour", "10 hours"]

        func score(_ c: Candidate, rank: Int) -> Double {
            let title = c.title.lowercased()
            let channel = c.channel.lowercased()
            var s = Double(rank) * 2 // earlier search results are usually better

            if let d = c.duration, track.duration > 0 {
                let diff = abs(d - track.duration)
                s += diff <= 3 ? 0 : min(diff, 600) * 1.5
            } else {
                s += 30
            }
            let core = LyricsService.cleanTitle(wantedTitle)
            if !title.contains(core) { s += 40 }
            if channel.contains(artist) || channel.hasSuffix(" - topic") { s -= 15 }
            if title.contains("official audio") || title.contains("audio") { s -= 8 }
            if channel.hasSuffix(" - topic") { s -= 10 }
            if title.contains("official video") || title.contains("music video") { s += 4 }
            for word in badWords where title.contains(word) && !wantedTitle.contains(word) {
                s += 35
            }
            return s
        }

        return candidates.prefix(12).enumerated()
            .map { ($0.element, score($0.element, rank: $0.offset)) }
            .min { $0.1 < $1.1 }?.0
    }

    /// YouTube InnerTube search (same endpoint the website uses), parsed for videoRenderer items.
    private func search(_ query: String) async throws -> [Candidate] {
        var request = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB", "clientVersion": "2.20241126.01.00", "hl": "en", "gl": "US"]],
            "query": query,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await session.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data)
        var out: [Candidate] = []
        Self.collectVideos(json, into: &out)
        if out.isEmpty { throw ResolverError.noMatch }
        return out
    }

    private static func collectVideos(_ node: Any, into out: inout [Candidate]) {
        if let dict = node as? [String: Any] {
            if let v = dict["videoRenderer"] as? [String: Any], let id = v["videoId"] as? String {
                let title = ((v["title"] as? [String: Any])?["runs"] as? [[String: Any]])?
                    .compactMap { $0["text"] as? String }.joined() ?? ""
                let channel = (((v["ownerText"] as? [String: Any])?["runs"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
                let length = (v["lengthText"] as? [String: Any])?["simpleText"] as? String
                out.append(Candidate(id: id, title: title, channel: channel, duration: length.flatMap(parseDuration)))
                return
            }
            for value in dict.values { collectVideos(value, into: &out) }
        } else if let array = node as? [Any] {
            for value in array { collectVideos(value, into: &out) }
        }
    }

    private static func parseDuration(_ text: String) -> Double? {
        let parts = text.split(separator: ":").compactMap { Double($0) }
        guard !parts.isEmpty else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
}
