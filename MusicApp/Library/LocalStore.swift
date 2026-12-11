import Foundation

/// File layout:
///   Documents/Offline/<trackID>/audio.m4a   – downloaded audio
///   Documents/Offline/<trackID>/cover.jpg   – artwork
///   Documents/Offline/<trackID>/lyrics.lrc  – synced lyrics
///   Documents/Offline/<trackID>/track.json  – metadata
///   Caches/Stream/<trackID>.m4a             – temporary streaming cache
///   Application Support/library.json        – likes + playlists
enum LocalStore {
    static let fm = FileManager.default

    static var documents: URL { fm.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    static var offlineRoot: URL {
        let url = documents.appendingPathComponent("Offline", isDirectory: true)
        ensureDirectory(url, excludeFromBackup: true)
        return url
    }

    static var streamCache: URL {
        let url = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Stream", isDirectory: true)
        ensureDirectory(url, excludeFromBackup: true)
        return url
    }

    static var appSupport: URL {
        let url = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        ensureDirectory(url, excludeFromBackup: false)
        return url
    }

    // MARK: Offline track folders

    static func folder(for trackID: String) -> URL {
        offlineRoot.appendingPathComponent(safe(trackID), isDirectory: true)
    }

    static func audioFile(for trackID: String) -> URL { folder(for: trackID).appendingPathComponent("audio.m4a") }
    static func artworkFile(for trackID: String) -> URL { folder(for: trackID).appendingPathComponent("cover.jpg") }
    static func lyricsFile(for trackID: String) -> URL { folder(for: trackID).appendingPathComponent("lyrics.lrc") }
    static func metadataFile(for trackID: String) -> URL { folder(for: trackID).appendingPathComponent("track.json") }

    static func isDownloaded(_ trackID: String) -> Bool {
        fm.fileExists(atPath: audioFile(for: trackID).path)
    }

    static func localAudio(for trackID: String) -> URL? {
        let url = audioFile(for: trackID)
        return fm.fileExists(atPath: url.path) ? url : nil
    }

    static func localArtwork(for trackID: String) -> URL? {
        let url = artworkFile(for: trackID)
        return fm.fileExists(atPath: url.path) ? url : nil
    }

    static func loadLyrics(for trackID: String) -> Lyrics? {
        guard let text = try? String(contentsOf: lyricsFile(for: trackID), encoding: .utf8), !text.isEmpty else {
            return nil
        }
        let synced = LRCParser.parse(text)
        return Lyrics(synced: synced, plain: synced.isEmpty ? text : synced.map(\.text).joined(separator: "\n"))
    }

    /// All tracks that have a complete download on disk.
    static func downloadedTracks() -> [Track] {
        guard let dirs = try? fm.contentsOfDirectory(at: offlineRoot, includingPropertiesForKeys: [.creationDateKey]) else {
            return []
        }
        let decoder = JSONDecoder()
        return dirs.compactMap { dir -> (Track, Date)? in
            guard fm.fileExists(atPath: dir.appendingPathComponent("audio.m4a").path),
                  let data = try? Data(contentsOf: dir.appendingPathComponent("track.json")),
                  let track = try? decoder.decode(Track.self, from: data) else { return nil }
            let date = (try? dir.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return (track, date)
        }
        .sorted { $0.1 > $1.1 }
        .map(\.0)
    }

    static func deleteDownload(_ trackID: String) {
        try? fm.removeItem(at: folder(for: trackID))
    }

    static func offlineSizeBytes() -> Int64 {
        guard let e = fm.enumerator(at: offlineRoot, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in e {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    // MARK: Helpers

    static func ensureDirectory(_ url: URL, excludeFromBackup: Bool) {
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
        if excludeFromBackup { self.excludeFromBackup(url) }
    }

    /// Sets NSURLIsExcludedFromBackupKey = true so offline media never bloats iCloud backups.
    static func excludeFromBackup(_ url: URL) {
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? u.setResourceValues(values)
    }

    static func safe(_ id: String) -> String {
        id.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
    }

    static func clearStreamCache(keepingNewest count: Int = 30) {
        guard let files = try? fm.contentsOfDirectory(at: streamCache, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let sorted = files.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }
        for file in sorted.dropFirst(count) { try? fm.removeItem(at: file) }
    }
}
