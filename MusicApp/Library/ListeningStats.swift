import Foundation

/// On-device listening history used for Home recommendations: play counts per song and
/// per artist, with each artist's Deezer ID. Nothing leaves the phone and no login is needed.
///
/// Stored as its own JSON file in Application Support (`listening-stats.json`), so the
/// `Documents/Offline` download layout and `library.json` are never touched.
@MainActor
final class ListeningStats: ObservableObject {
    static let shared = ListeningStats()

    struct ArtistStat: Codable, Hashable {
        var id: Int
        var name: String
        var plays: Int
        var lastPlayed: Date
    }

    /// Per-artist play counts, keyed by Deezer artist ID.
    @Published private(set) var artists: [Int: ArtistStat] = [:]
    /// Per-song play counts, keyed by track ID ("dz-…").
    @Published private(set) var trackPlays: [String: Int] = [:]

    private struct Snapshot: Codable {
        var artists: [Int: ArtistStat]
        var trackPlays: [String: Int]
    }

    private var fileURL: URL { LocalStore.appSupport.appendingPathComponent("listening-stats.json") }
    private var saveTask: Task<Void, Never>?

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let snap = try? JSONDecoder().decode(Snapshot.self, from: data) {
            artists = snap.artists
            trackPlays = snap.trackPlays
        }
    }

    /// Called once each time a song starts playing.
    func recordPlay(_ track: Track) {
        trackPlays[track.id, default: 0] += 1
        if let id = track.artistID {
            var stat = artists[id] ?? ArtistStat(id: id, name: track.artist, plays: 0, lastPlayed: .distantPast)
            stat.plays += 1
            stat.name = track.artist
            stat.lastPlayed = Date()
            artists[id] = stat
        }
        scheduleSave()
    }

    /// First launch after updating: count the existing "recently played" list once,
    /// so people who already used the app get personal shelves straight away.
    func seedIfEmpty(from recent: [Track]) {
        guard artists.isEmpty, trackPlays.isEmpty, !recent.isEmpty else { return }
        for track in recent.reversed() { recordPlay(track) }
    }

    // MARK: Ranking

    struct Seed: Hashable, Sendable {
        let id: Int
        let name: String
    }

    /// The device's top artists, scored from plays, likes and downloads.
    /// A like counts as 3 plays and a download as 2, because both are deliberate choices.
    func topArtists(_ count: Int, liked: [Track], downloaded: [Track]) -> [Seed] {
        var score: [Int: Double] = [:]
        var names: [Int: String] = [:]
        for stat in artists.values {
            score[stat.id, default: 0] += Double(stat.plays)
            names[stat.id] = stat.name
        }
        for t in liked { if let id = t.artistID { score[id, default: 0] += 3; names[id] = names[id] ?? t.artist } }
        for t in downloaded { if let id = t.artistID { score[id, default: 0] += 2; names[id] = names[id] ?? t.artist } }
        return score
            .sorted { $0.value != $1.value ? $0.value > $1.value : (artists[$0.key]?.lastPlayed ?? .distantPast) > (artists[$1.key]?.lastPlayed ?? .distantPast) }
            .prefix(count)
            .compactMap { entry in names[entry.key].map { Seed(id: entry.key, name: $0) } }
    }

    /// True when this phone has any play, like or download history at all.
    func hasHistory(liked: [Track], downloaded: [Track]) -> Bool {
        !trackPlays.isEmpty || !liked.isEmpty || !downloaded.isEmpty
    }

    // MARK: Persistence

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        let snap = Snapshot(artists: artists, trackPlays: trackPlays)
        guard let data = try? JSONEncoder().encode(snap) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
