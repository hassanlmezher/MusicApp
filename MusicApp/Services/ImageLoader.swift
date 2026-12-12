import Combine
import Network
import SwiftUI
import UIKit

/// Memory + disk cached image loading. Song artwork is always resolved local-first, so covers show offline.
actor ImageLoader {
    static let shared = ImageLoader()

    private let memory = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private var repairRequested: Set<String> = []
    private let urlCache = URLCache(memoryCapacity: 30 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024)
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = urlCache
        config.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: config)
    }()

    private var palettes: [String: [Color]] = [:]

    /// Longest side used for list thumbnails decoded from the local 1400 px cover.
    static let thumbnailPixels: CGFloat = 320

    init() { memory.countLimit = 300 }

    // MARK: Song artwork (local first)

    /// Best available cover for a song, in this order:
    /// 1. the offline `cover.jpg` saved next to the download,
    /// 2. artwork embedded in the downloaded `.m4a`,
    /// 3. a copy of either artwork URL already in the HTTP cache (works offline),
    /// 4. the network, only when online.
    func artwork(for track: Track, large: Bool) async -> UIImage? {
        let localKey = "local:\(track.id):\(large ? "l" : "s")" as NSString
        if let hit = memory.object(forKey: localKey) { return hit }
        if let task = inFlight[localKey as String] { return await task.value }

        let maxPixels: CGFloat? = large ? nil : Self.thumbnailPixels
        // Decode off this actor so one large cover never blocks other thumbnails.
        let task = Task<UIImage?, Never>.detached(priority: .userInitiated) {
            await ArtworkStore.localImage(for: track, maxPixels: maxPixels)
        }
        inFlight[localKey as String] = task
        let local = await task.value
        inFlight[localKey as String] = nil
        if let local {
            memory.setObject(local, forKey: localKey)
            return local
        }

        // A downloaded song without a usable cover: repair it in the background (once per launch).
        if LocalStore.isDownloaded(track.id), !repairRequested.contains(track.id) {
            repairRequested.insert(track.id)
            Task.detached(priority: .utility) { await ArtworkStore.repair(track) }
        }

        let urls = (large ? [track.artworkURL, track.artworkSmallURL] : [track.artworkSmallURL, track.artworkURL])
            .compactMap { $0 }
        for url in urls {
            if let hit = memory.object(forKey: url.absoluteString as NSString) { return hit }
        }
        for url in urls {
            if let img = cachedImage(for: url) {
                memory.setObject(img, forKey: url.absoluteString as NSString)
                return img
            }
        }
        guard NetworkMonitor.shared.isOnline else { return nil }
        for url in urls {
            if let img = await image(for: url) { return img }
        }
        return nil
    }

    /// Image already in the HTTP cache, without touching the network.
    func cachedImage(for url: URL) -> UIImage? {
        guard let data = urlCache.cachedResponse(for: URLRequest(url: url))?.data else { return nil }
        return UIImage(data: data)
    }

    /// Drops cached copies after a cover file was written, so views pick up the new image.
    func invalidate(trackID: String) {
        memory.removeObject(forKey: "local:\(trackID):l" as NSString)
        memory.removeObject(forKey: "local:\(trackID):s" as NSString)
        palettes["track:\(trackID)"] = nil
        repairRequested.remove(trackID)
    }

    /// Representative colours of a song's artwork (local cover first, so it works offline).
    func palette(for track: Track) async -> [Color] {
        let key = "track:\(track.id)"
        if let hit = palettes[key] { return hit }
        guard let img = await artwork(for: track, large: false) else { return [] }
        let colors = ArtworkPalette.colors(from: img)
        if !colors.isEmpty { palettes[key] = colors }
        return colors
    }

    // MARK: Generic images (albums, artists, genres)

    /// Representative colours of an artwork, for ambient backgrounds.
    func palette(for url: URL?, localFile: URL? = nil) async -> [Color] {
        let key = localFile?.path ?? url?.absoluteString ?? ""
        if let hit = palettes[key] { return hit }
        guard let img = await image(for: url, localFile: localFile) else { return [] }
        let colors = ArtworkPalette.colors(from: img)
        palettes[key] = colors
        return colors
    }

    func image(for url: URL?, localFile: URL? = nil) async -> UIImage? {
        if let localFile {
            let key = localFile.path as NSString
            if let hit = memory.object(forKey: key) { return hit }
            if let img = UIImage(contentsOfFile: localFile.path) {
                memory.setObject(img, forKey: key)
                return img
            }
        }
        guard let url else { return nil }
        let key = url.absoluteString
        if let hit = memory.object(forKey: key as NSString) { return hit }
        if let task = inFlight[key] { return await task.value }

        let session = self.session
        let task = Task<UIImage?, Never> {
            guard let result = try? await session.data(from: url) else { return nil }
            guard let img = UIImage(data: result.0) else { return nil }
            return await img.byPreparingForDisplay() ?? img
        }
        inFlight[key] = task
        let img = await task.value
        inFlight[key] = nil
        if let img { memory.setObject(img, forKey: key as NSString) }
        return img
    }
}

extension Notification.Name {
    /// Posted on the main thread with `userInfo["id"]` after a song's offline cover was written.
    static let artworkUpdated = Notification.Name("MusicApp.artworkUpdated")
}

/// SwiftUI artwork view: local cover → embedded / cached artwork → network → placeholder.
struct ArtworkView: View {
    var url: URL?
    var localFile: URL?
    var track: Track?
    var large = false
    var cornerRadius: CGFloat = 8
    var symbol: String = "music.note"

    @State private var image: UIImage?
    @State private var revision = 0

    private var loadKey: String {
        if let track { return "\(track.id)|\(large)|\(revision)" }
        return (localFile?.path ?? "") + (url?.absoluteString ?? "")
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                LinearGradient(colors: [Color(white: 0.18), Color(white: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: loadKey) {
            let loaded: UIImage?
            if let track {
                loaded = await ImageLoader.shared.artwork(for: track, large: large)
            } else {
                loaded = await ImageLoader.shared.image(for: url, localFile: localFile)
            }
            guard !Task.isCancelled else { return }
            // Keep showing the previous image if a refresh found nothing better.
            if loaded == nil && image != nil && track != nil { return }
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
        }
        .onReceive(NotificationCenter.default.publisher(for: .artworkUpdated)) { note in
            guard let track, note.userInfo?["id"] as? String == track.id else { return }
            revision += 1
        }
    }
}

extension ArtworkView {
    init(track: Track, large: Bool = false, cornerRadius: CGFloat = 8) {
        self.init(url: nil, localFile: nil, track: track, large: large, cornerRadius: cornerRadius)
    }
}

/// Reachability, so the UI can show an offline state and the player can skip non-downloaded songs.
final class NetworkMonitor: ObservableObject, @unchecked Sendable {
    static let shared = NetworkMonitor()

    @Published private(set) var isOnlinePublished = true
    private(set) var isOnline = true

    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            self?.isOnline = online
            DispatchQueue.main.async { self?.isOnlinePublished = online }
        }
        monitor.start(queue: DispatchQueue(label: "network.monitor"))
    }
}
