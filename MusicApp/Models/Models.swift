import Foundation

/// A single song. Metadata comes from the Deezer public catalog.
struct Track: Codable, Identifiable, Hashable, Sendable {
    /// Stable identifier, e.g. "dz-3135556".
    let id: String
    var title: String
    var artist: String
    var album: String
    var artistID: Int?
    var albumID: Int?
    /// Duration in seconds.
    var duration: Double
    var artworkURL: URL?
    var artworkSmallURL: URL?
    var explicit: Bool = false

    var searchQuery: String { "\(artist) - \(title)" }
}

struct Album: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var title: String
    var artist: String
    var artistID: Int?
    var coverURL: URL?
    var coverSmallURL: URL?
    var trackCount: Int?
    var releaseDate: String?
}

struct Artist: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var name: String
    var pictureURL: URL?
    var pictureSmallURL: URL?
    var fanCount: Int?
}

struct Genre: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var name: String
    var pictureURL: URL?
}

struct Playlist: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var tracks: [Track] = []
    var created = Date()
}

struct LyricLine: Identifiable, Hashable, Sendable {
    let id: Int
    let time: Double
    let text: String
}

struct Lyrics: Sendable, Hashable {
    var synced: [LyricLine]
    var plain: String?
    var instrumental: Bool = false

    var isEmpty: Bool { synced.isEmpty && (plain?.isEmpty ?? true) }
}

enum RepeatMode: String, Codable, CaseIterable {
    case off, all, one

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var symbol: String { self == .one ? "repeat.1" : "repeat" }
}

extension Double {
    /// "3:07" style formatting.
    var mmss: String {
        guard isFinite, self >= 0 else { return "0:00" }
        let total = Int(self.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
