import Foundation
import UIKit

/// Persistent, unlimited offline download manager.
///
/// * Resolves each song to its best M4A audio stream on-device.
/// * Downloads with a background `URLSession` so transfers continue while the app is suspended.
/// * Stores audio (.m4a), artwork (.jpg) and synced lyrics (.lrc) under Documents/Offline,
///   excluded from iCloud backup. There is no cap on the number of songs.
@MainActor
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()
    static let sessionIdentifier = "com.musicapp.player.background-downloads"

    enum State: Equatable {
        case idle
        case queued
        case resolving
        case downloading(Double)
        case finishing
        case downloaded
        case failed(String)

        var isActive: Bool {
            switch self {
            case .queued, .resolving, .downloading, .finishing: return true
            default: return false
            }
        }
    }

    @Published private(set) var states: [String: State] = [:]
    @Published private(set) var downloaded: [Track] = []

    /// Set by the app delegate when iOS relaunches us to deliver background session events.
    var backgroundCompletionHandler: (() -> Void)?

    private var waiting: [Track] = []
    private var activeResolves = 0
    private let maxConcurrentResolves = 3
    private var pending: [String: Track] = [:] { didSet { savePending() } }
    private var lastProgress: [String: Double] = [:]

    private let delegate = DownloadSessionDelegate()
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.allowsCellularAccess = true
        config.timeoutIntervalForResource = 60 * 60 * 6
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }()

    private init() {
        downloaded = LocalStore.downloadedTracks()
        for t in downloaded { states[t.id] = .downloaded }
        pending = loadPending()
        delegate.manager = self

        // Reattach to transfers that survived an app relaunch.
        session.getAllTasks { [weak self] tasks in
            let ids = Set(tasks.compactMap(\.taskDescription))
            Task { @MainActor [weak self] in
                guard let self else { return }
                for id in ids where self.states[id] != .downloaded { self.states[id] = .downloading(0) }
                // Pending entries without a live task were interrupted: restart them.
                for (id, track) in self.pending where !ids.contains(id) && !LocalStore.isDownloaded(id) {
                    self.enqueue(track)
                }
            }
        }
    }

    // MARK: Public API

    func state(for track: Track) -> State { states[track.id] ?? .idle }

    func isDownloaded(_ track: Track) -> Bool { states[track.id] == .downloaded }

    func download(_ track: Track) {
        let current = state(for: track)
        guard current != .downloaded, !current.isActive else { return }
        enqueue(track)
    }

    func download(_ tracks: [Track]) {
        for track in tracks { download(track) }
    }

    func toggle(_ track: Track) {
        switch state(for: track) {
        case .downloaded: delete(track)
        case let s where s.isActive: cancel(track)
        default: download(track)
        }
    }

    func cancel(_ track: Track) {
        waiting.removeAll { $0.id == track.id }
        pending[track.id] = nil
        states[track.id] = LocalStore.isDownloaded(track.id) ? State.downloaded : State.idle
        session.getAllTasks { tasks in
            tasks.filter { $0.taskDescription == track.id }.forEach { $0.cancel() }
        }
    }

    func delete(_ track: Track) {
        cancel(track)
        LocalStore.deleteDownload(track.id)
        states.removeValue(forKey: track.id)
        downloaded.removeAll { $0.id == track.id }
    }

    func deleteAll() {
        for t in downloaded { LocalStore.deleteDownload(t.id); states.removeValue(forKey: t.id) }
        downloaded.removeAll()
    }

    var activeCount: Int { states.values.filter(\.isActive).count }

    // MARK: Pipeline

    private func enqueue(_ track: Track) {
        pending[track.id] = track
        states[track.id] = .queued
        waiting.append(track)
        pump()
    }

    private func pump() {
        while activeResolves < maxConcurrentResolves, !waiting.isEmpty {
            let track = waiting.removeFirst()
            guard pending[track.id] != nil else { continue }
            activeResolves += 1
            states[track.id] = .resolving
            Task { [weak self] in
                do {
                    let stream = try await StreamResolver.shared.resolve(track)
                    guard let self else { return }
                    self.activeResolves -= 1
                    guard self.pending[track.id] != nil else { self.pump(); return }
                    var request = URLRequest(url: stream.url)
                    request.setValue("bytes=0-", forHTTPHeaderField: "Range")
                    let task = self.session.downloadTask(with: request)
                    task.taskDescription = track.id
                    task.priority = URLSessionTask.highPriority
                    task.resume()
                    self.states[track.id] = .downloading(0)
                } catch {
                    guard let self else { return }
                    self.activeResolves -= 1
                    self.states[track.id] = .failed(error.localizedDescription)
                    self.pending[track.id] = nil
                }
                self?.pump()
            }
        }
    }

    // MARK: Delegate callbacks (main actor)

    fileprivate func progress(_ id: String, _ value: Double) {
        guard pending[id] != nil else { return }
        if let last = lastProgress[id], value - last < 0.01, value < 1 { return }
        lastProgress[id] = value
        states[id] = .downloading(value)
    }

    fileprivate func finished(_ id: String, stagedFile: URL) {
        guard let track = pending[id] else {
            try? FileManager.default.removeItem(at: stagedFile)
            return
        }
        states[id] = .finishing
        Task { [weak self] in
            do {
                let folder = LocalStore.folder(for: id)
                LocalStore.ensureDirectory(folder, excludeFromBackup: true)
                try await AudioPreparer.makeReadable(stagedFile, destination: LocalStore.audioFile(for: id))

                // Metadata
                let meta = try JSONEncoder().encode(track)
                try meta.write(to: LocalStore.metadataFile(for: id), options: .atomic)

                // Cover art (high-res when available)
                if let artURL = await ArtworkService.shared.bestArtworkURL(for: track) ?? track.artworkURL,
                   let result = try? await URLSession.shared.data(from: artURL),
                   let image = UIImage(data: result.0),
                   let jpg = image.jpegData(compressionQuality: 0.9) {
                    try? jpg.write(to: LocalStore.artworkFile(for: id), options: .atomic)
                }

                // Synced lyrics
                if let lrc = await LyricsService.shared.rawLRC(for: track) {
                    try? lrc.write(to: LocalStore.lyricsFile(for: id), atomically: true, encoding: .utf8)
                }

                LocalStore.excludeFromBackup(folder)
                guard let self else { return }
                self.pending[id] = nil
                self.lastProgress[id] = nil
                self.states[id] = .downloaded
                self.downloaded.removeAll { $0.id == id }
                self.downloaded.insert(track, at: 0)
            } catch {
                LocalStore.deleteDownload(id)
                guard let self else { return }
                self.pending[id] = nil
                self.states[id] = .failed(error.localizedDescription)
            }
        }
    }

    fileprivate func failed(_ id: String, error: Error) {
        guard let track = pending[id] else { return }
        if (error as? URLError)?.code == .cancelled { return }
        pending[id] = nil
        lastProgress[id] = nil
        states[id] = .failed(error.localizedDescription)
        // The stream URL may have expired; resolve fresh on the next attempt.
        Task { await StreamResolver.shared.forget(track) }
    }

    fileprivate func sessionFinishedEvents() {
        backgroundCompletionHandler?()
        backgroundCompletionHandler = nil
    }

    // MARK: Persistence of in-flight jobs

    private static let pendingKey = "downloads.pending"

    private func savePending() {
        if let data = try? JSONEncoder().encode(Array(pending.values)) {
            UserDefaults.standard.set(data, forKey: Self.pendingKey)
        }
    }

    private func loadPending() -> [String: Track] {
        guard let data = UserDefaults.standard.data(forKey: Self.pendingKey),
              let tracks = try? JSONDecoder().decode([Track].self, from: data) else { return [:] }
        return Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }
}

/// URLSession delegate living off the main actor; forwards events to the manager.
final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    weak var manager: DownloadManager?

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription, totalBytesExpectedToWrite > 0 else { return }
        let p = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor [weak self] in self?.manager?.progress(id, p) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(status) else {
            let err = NSError(domain: "Download", code: status,
                              userInfo: [NSLocalizedDescriptionKey: "Server returned HTTP \(status)"])
            Task { @MainActor [weak self] in self?.manager?.failed(id, error: err) }
            return
        }
        // The temp file is deleted when this method returns: move it synchronously.
        let folder = LocalStore.folder(for: id)
        LocalStore.ensureDirectory(folder, excludeFromBackup: true)
        let staged = folder.appendingPathComponent("incoming-\(UUID().uuidString).m4a")
        do {
            try FileManager.default.moveItem(at: location, to: staged)
            Task { @MainActor [weak self] in self?.manager?.finished(id, stagedFile: staged) }
        } catch {
            Task { @MainActor [weak self] in self?.manager?.failed(id, error: error) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let id = task.taskDescription else { return }
        Task { @MainActor [weak self] in self?.manager?.failed(id, error: error) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor [weak self] in self?.manager?.sessionFinishedEvents() }
    }
}
