import Foundation
import SwiftUI

/// Home screen content. With local history it builds "Suggested for You" and
/// "More Like <Artist>" from the phone's top three artists; with no history at all
/// it falls back to Deezer's global chart.
@MainActor
final class HomeFeed: ObservableObject {
    struct MoreLike: Identifiable, Hashable {
        let seed: ListeningStats.Seed
        var tracks: [Track]
        var artists: [Artist]
        var id: Int { seed.id }
    }

    @Published private(set) var isPersonalized = false
    @Published private(set) var suggested: [Track] = []
    @Published private(set) var moreLike: [MoreLike] = []
    @Published private(set) var chartTracks: [Track] = []
    @Published private(set) var chartAlbums: [Album] = []
    @Published private(set) var error: String?
    @Published private(set) var isLoading = false

    private var lastSeeds: [ListeningStats.Seed] = []
    private let api = DeezerAPI.shared

    /// Tracks the DJ card can fall back to when it can't build its own mix.
    var fallbackTracks: [Track] { isPersonalized ? suggested : chartTracks }

    var isEmpty: Bool { suggested.isEmpty && moreLike.isEmpty && chartTracks.isEmpty }

    func load(force: Bool = false) async {
        let stats = ListeningStats.shared
        let library = LibraryStore.shared
        let downloaded = DownloadManager.shared.downloaded
        stats.seedIfEmpty(from: library.recent)

        guard stats.hasHistory(liked: library.liked, downloaded: downloaded) else {
            await loadCharts(force: force)
            return
        }
        let seeds = stats.topArtists(3, liked: library.liked, downloaded: downloaded)
        guard !seeds.isEmpty else {
            // History exists but no song carries a Deezer artist ID (e.g. very old data).
            await loadCharts(force: force)
            return
        }
        if !force, isPersonalized, seeds == lastSeeds, !suggested.isEmpty { return }

        isLoading = true
        defer { isLoading = false }

        let known = Set(stats.trackPlays.keys).union(library.liked.map(\.id))
        var radioBySeed: [Int: [Track]] = [:]
        var relatedBySeed: [Int: [Artist]] = [:]

        await withTaskGroup(of: (Int, [Track], [Artist]).self) { group in
            for seed in seeds {
                group.addTask { [api] in
                    async let radio = try? api.artistRadio(seed.id, limit: 30)
                    async let related = try? api.relatedArtists(seed.id, limit: 10)
                    var tracks = await radio ?? []
                    if tracks.isEmpty { tracks = (try? await api.artistTopTracks(seed.id, limit: 20)) ?? [] }
                    return (seed.id, tracks, await related ?? [])
                }
            }
            for await (id, tracks, artists) in group {
                radioBySeed[id] = tracks
                relatedBySeed[id] = artists
            }
        }

        // "More Like <Artist>": top songs from the artists most similar to each seed.
        var shelves: [MoreLike] = []
        await withTaskGroup(of: (Int, [Track]).self) { group in
            for seed in seeds {
                let similar = Array((relatedBySeed[seed.id] ?? []).prefix(5))
                group.addTask { [api] in
                    var songs: [Track] = []
                    for artist in similar {
                        let top = (try? await api.artistTopTracks(artist.id, limit: 3)) ?? []
                        songs += top.prefix(2)
                    }
                    return (seed.id, songs)
                }
            }
            for await (id, songs) in group {
                guard let seed = seeds.first(where: { $0.id == id }) else { continue }
                var fresh = songs.filter { !known.contains($0.id) }
                if fresh.count < 4 { fresh = songs }
                if fresh.isEmpty { fresh = Array((radioBySeed[id] ?? []).filter { $0.artistID != id }.prefix(10)) }
                guard !fresh.isEmpty || !(relatedBySeed[id] ?? []).isEmpty else { continue }
                shelves.append(MoreLike(seed: seed, tracks: fresh, artists: relatedBySeed[id] ?? []))
            }
        }
        shelves.sort { a, b in
            (seeds.firstIndex(of: a.seed) ?? 0) < (seeds.firstIndex(of: b.seed) ?? 0)
        }

        // "Suggested for You": the three radios interleaved, songs you've already played left out.
        var mix: [Track] = []
        var seen = Set<String>()
        let radios = seeds.map { radioBySeed[$0.id] ?? [] }
        let longest = radios.map(\.count).max() ?? 0
        for i in 0..<longest {
            for radio in radios where i < radio.count {
                let t = radio[i]
                if !known.contains(t.id), seen.insert(t.id).inserted { mix.append(t) }
            }
        }
        if mix.count < 10 {
            for radio in radios { for t in radio where seen.insert(t.id).inserted { mix.append(t) } }
        }

        guard !mix.isEmpty || !shelves.isEmpty else {
            // Offline or Deezer unreachable: keep what we had, say so if there is nothing.
            if suggested.isEmpty && moreLike.isEmpty {
                error = "Couldn't load your recommendations. Pull to retry."
            }
            return
        }
        withAnimation(Motion.smooth) {
            isPersonalized = true
            suggested = Array(mix.prefix(30))
            moreLike = shelves
            chartTracks = []
            chartAlbums = []
            error = nil
        }
        lastSeeds = seeds
    }

    private func loadCharts(force: Bool) async {
        guard force || chartTracks.isEmpty || isPersonalized else { return }
        isLoading = true
        defer { isLoading = false }
        async let t = try? api.chartTracks()
        async let a = try? api.chartAlbums()
        let (tracks, albums) = await (t, a)
        withAnimation(Motion.smooth) {
            isPersonalized = false
            suggested = []
            moreLike = []
            chartTracks = tracks ?? chartTracks
            chartAlbums = albums ?? chartAlbums
            error = (tracks == nil && chartTracks.isEmpty) ? "Couldn't load charts. Pull to retry." : nil
        }
    }
}
