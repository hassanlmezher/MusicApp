import AVFoundation
import Combine
import ImageIO
import UIKit

/// Offline cover art for downloaded songs, stored as `Documents/Offline/<trackID>/cover.jpg`
/// (the same layout the app has always used, so existing downloads keep working).
enum ArtworkStore {
    /// Covers smaller than this (longest side, in pixels) are replaced by a sharper one when online.
    static let minimumPixels = 500

    // MARK: Reading

    /// Cover from disk only: `cover.jpg` first, then artwork embedded in the downloaded `.m4a`.
    /// Never touches the network. `maxPixels` downsamples for list thumbnails.
    static func localImage(for track: Track, maxPixels: CGFloat?) async -> UIImage? {
        if let file = LocalStore.localArtwork(for: track.id), let img = decode(file, maxPixels: maxPixels) {
            return img
        }
        if let audio = LocalStore.localAudio(for: track.id), let img = await embeddedArtwork(in: audio) {
            if let maxPixels {
                return await img.byPreparingThumbnail(ofSize: fittedSize(img.size, maxPixels: maxPixels)) ?? img
            }
            return await img.byPreparingForDisplay() ?? img
        }
        return nil
    }

    /// Decodes with ImageIO (off the main thread, downsampled when asked).
    static func decode(_ file: URL, maxPixels: CGFloat?) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let cg: CGImage?
        if let maxPixels {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            ]
            cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        } else {
            cg = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
        return cg.map { UIImage(cgImage: $0) }
    }

    /// Longest side of the image file in pixels, read from the header without decoding it.
    static func pixelSize(of file: URL) -> Int? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return max(w, h)
    }

    static func embeddedArtwork(in audio: URL) async -> UIImage? {
        let asset = AVURLAsset(url: audio)
        guard let items = try? await asset.load(.commonMetadata) else { return nil }
        for item in AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork) {
            if let data = try? await item.load(.dataValue), let img = UIImage(data: data) { return img }
        }
        return nil
    }

    private static func fittedSize(_ size: CGSize, maxPixels: CGFloat) -> CGSize {
        let longest = max(size.width, size.height)
        guard longest > maxPixels, longest > 0 else { return size }
        let s = maxPixels / longest
        return CGSize(width: size.width * s, height: size.height * s)
    }

    // MARK: Writing

    /// True when the song has a readable cover that is sharp enough for the full-screen player.
    static func hasGoodCover(_ trackID: String) -> Bool {
        guard let file = LocalStore.localArtwork(for: trackID), let px = pixelSize(of: file) else { return false }
        return px >= minimumPixels
    }

    @discardableResult
    static func save(_ image: UIImage, for trackID: String) -> Bool {
        guard let jpg = image.jpegData(compressionQuality: 0.9) else { return false }
        let folder = LocalStore.folder(for: trackID)
        guard FileManager.default.fileExists(atPath: folder.path) else { return false }
        do {
            try jpg.write(to: LocalStore.artworkFile(for: trackID), options: .atomic)
        } catch {
            return false
        }
        Task {
            await ImageLoader.shared.invalidate(trackID: trackID)
            await MainActor.run {
                NotificationCenter.default.post(name: .artworkUpdated, object: nil, userInfo: ["id": trackID])
            }
        }
        return true
    }

    /// Downloads the sharpest cover available (iTunes 1400 px, then Deezer XL, then Deezer small)
    /// and saves it. Returns false when offline or nothing could be fetched.
    @discardableResult
    static func fetchAndSave(for track: Track) async -> Bool {
        guard NetworkMonitor.shared.isOnline else { return false }
        var candidates: [URL] = []
        if let best = await ArtworkService.shared.bestArtworkURL(for: track) { candidates.append(best) }
        candidates += [track.artworkURL, track.artworkSmallURL].compactMap { $0 }
        var seen = Set<URL>()
        for url in candidates where seen.insert(url).inserted {
            guard let result = try? await URLSession.shared.data(from: url),
                  (result.1 as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
                  let image = UIImage(data: result.0) else { continue }
            return save(image, for: track.id)
        }
        return false
    }

    /// Makes sure a downloaded song shows a cover offline:
    /// * no readable cover → save the best copy already on the phone (embedded or HTTP-cached) right away;
    /// * missing or low-res cover and online → fetch and save the full-size cover.
    static func repair(_ track: Track) async {
        guard LocalStore.isDownloaded(track.id), !hasGoodCover(track.id) else { return }

        let readable = LocalStore.localArtwork(for: track.id).flatMap { decode($0, maxPixels: 64) } != nil
        if !readable, let offline = await offlineCopy(for: track) {
            save(offline, for: track.id)
        }
        if NetworkMonitor.shared.isOnline {
            await fetchAndSave(for: track)
        }
    }

    /// Artwork already on the phone that isn't `cover.jpg`: embedded in the audio, or in the image cache.
    private static func offlineCopy(for track: Track) async -> UIImage? {
        if let audio = LocalStore.localAudio(for: track.id), let img = await embeddedArtwork(in: audio) {
            return img
        }
        for url in [track.artworkURL, track.artworkSmallURL].compactMap({ $0 }) {
            if let img = await ImageLoader.shared.cachedImage(for: url) { return img }
        }
        return nil
    }
}

/// One-time (per launch) pass over existing downloads that fixes missing or low-res covers,
/// and runs again whenever the internet comes back.
@MainActor
final class ArtworkBackfill {
    static let shared = ArtworkBackfill()

    private var running = false
    private var rerun = false
    private var subscription: AnyCancellable?

    func start() {
        guard subscription == nil else { return }
        subscription = NetworkMonitor.shared.$isOnlinePublished
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.run() }
    }

    func run() {
        guard !running else { rerun = true; return }
        running = true
        let tracks = DownloadManager.shared.downloaded
        Task.detached(priority: .utility) { [weak self] in
            for track in tracks {
                if Task.isCancelled { break }
                await ArtworkStore.repair(track)
            }
            await MainActor.run {
                guard let self else { return }
                self.running = false
                if self.rerun {
                    self.rerun = false
                    self.run()
                }
            }
        }
    }
}
