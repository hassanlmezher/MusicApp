import Foundation
import SwiftUI // IndexSet-based remove(atOffsets:) / move(fromOffsets:toOffset:)

/// Liked songs and user playlists, persisted as JSON in Application Support.
@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var liked: [Track] = []
    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var recent: [Track] = []

    private struct Snapshot: Codable {
        var liked: [Track]
        var playlists: [Playlist]
        var recent: [Track]?
    }

    private var fileURL: URL { LocalStore.appSupport.appendingPathComponent("library.json") }
    private var saveTask: Task<Void, Never>?

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let snap = try? JSONDecoder().decode(Snapshot.self, from: data) {
            liked = snap.liked
            playlists = snap.playlists
            recent = snap.recent ?? []
        }
    }

    // MARK: Likes

    func isLiked(_ track: Track) -> Bool { liked.contains { $0.id == track.id } }

    func toggleLike(_ track: Track) {
        if let i = liked.firstIndex(where: { $0.id == track.id }) {
            liked.remove(at: i)
        } else {
            liked.insert(track, at: 0)
        }
        scheduleSave()
    }

    func removeLiked(at offsets: IndexSet, in source: [Track]) {
        let ids = Set(offsets.map { source[$0].id })
        liked.removeAll { ids.contains($0.id) }
        scheduleSave()
    }

    // MARK: Recently played

    func markPlayed(_ track: Track) {
        recent.removeAll { $0.id == track.id }
        recent.insert(track, at: 0)
        if recent.count > 30 { recent.removeLast(recent.count - 30) }
        ListeningStats.shared.recordPlay(track)
        scheduleSave()
    }

    // MARK: Playlists

    @discardableResult
    func createPlaylist(named name: String, tracks: [Track] = []) -> Playlist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = Playlist(name: trimmed.isEmpty ? "New Playlist" : trimmed, tracks: tracks)
        playlists.insert(p, at: 0)
        scheduleSave()
        return p
    }

    func playlist(_ id: UUID) -> Playlist? { playlists.first { $0.id == id } }

    func rename(_ id: UUID, to name: String) {
        guard let i = index(of: id) else { return }
        playlists[i].name = name
        scheduleSave()
    }

    func deletePlaylists(at offsets: IndexSet) {
        playlists.remove(atOffsets: offsets)
        scheduleSave()
    }

    func delete(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        scheduleSave()
    }

    func add(_ tracks: [Track], to id: UUID) {
        guard let i = index(of: id) else { return }
        let existing = Set(playlists[i].tracks.map(\.id))
        playlists[i].tracks.append(contentsOf: tracks.filter { !existing.contains($0.id) })
        scheduleSave()
    }

    func removeTracks(at offsets: IndexSet, from id: UUID) {
        guard let i = index(of: id) else { return }
        playlists[i].tracks.remove(atOffsets: offsets)
        scheduleSave()
    }

    func moveTracks(from source: IndexSet, to destination: Int, in id: UUID) {
        guard let i = index(of: id) else { return }
        playlists[i].tracks.move(fromOffsets: source, toOffset: destination)
        scheduleSave()
    }

    private func index(of id: UUID) -> Int? { playlists.firstIndex { $0.id == id } }

    // MARK: Persistence

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        let snap = Snapshot(liked: liked, playlists: playlists, recent: recent)
        guard let data = try? JSONEncoder().encode(snap) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
