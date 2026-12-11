import Combine
import Network
import SwiftUI
import UIKit

/// Memory + disk cached image loading; prefers the offline cover file when present.
actor ImageLoader {
    static let shared = ImageLoader()

    private let memory = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 30 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024)
        config.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: config)
    }()

    private var palettes: [String: [Color]] = [:]

    init() { memory.countLimit = 300 }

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
            return UIImage(data: result.0)
        }
        inFlight[key] = task
        let img = await task.value
        inFlight[key] = nil
        if let img { memory.setObject(img, forKey: key as NSString) }
        return img
    }
}

/// SwiftUI artwork view: local cover → cached remote → placeholder.
struct ArtworkView: View {
    var url: URL?
    var localFile: URL?
    var cornerRadius: CGFloat = 8
    var symbol: String = "music.note"

    @State private var image: UIImage?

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
        .task(id: (localFile?.path ?? "") + (url?.absoluteString ?? "")) {
            let loaded = await ImageLoader.shared.image(for: url, localFile: localFile)
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
        }
    }
}

extension ArtworkView {
    init(track: Track, large: Bool = false, cornerRadius: CGFloat = 8) {
        self.init(url: large ? (track.artworkURL ?? track.artworkSmallURL) : (track.artworkSmallURL ?? track.artworkURL),
                  localFile: LocalStore.localArtwork(for: track.id),
                  cornerRadius: cornerRadius)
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
