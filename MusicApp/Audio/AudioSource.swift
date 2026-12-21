import AVFoundation
import Foundation

/// Decides where audio comes from: the offline download if present, otherwise a resolved stream
/// that is fetched into a small on-disk cache so it can be fed through AVAudioEngine (needed for the EQ).
enum AudioSource {
    static func cacheFile(for track: Track) -> URL {
        LocalStore.streamCache.appendingPathComponent("\(LocalStore.safe(track.id)).m4a")
    }

    /// Audio that is already on the device (offline download or stream cache).
    static func readyFile(for track: Track) async -> URL? {
        if let local = LocalStore.localAudio(for: track.id) {
            return local
        }
        let cached = cacheFile(for: track)
        if FileManager.default.fileExists(atPath: cached.path), AudioPreparer.canOpen(cached) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: cached.path)
            return cached
        }
        return nil
    }

    static func playableFile(for track: Track) async throws -> URL {
        if let ready = await readyFile(for: track) { return ready }
        let cached = cacheFile(for: track)
        let stream = try await StreamResolver.shared.resolve(track)
        let partial = LocalStore.streamCache.appendingPathComponent("partial-\(UUID().uuidString).m4a")
        do {
            try await ChunkedDownloader.download(stream.url, to: partial)
        } catch {
            // URL might have expired / been rejected: force a fresh resolve once.
            await StreamResolver.shared.forget(track)
            let retry = try await StreamResolver.shared.resolve(track)
            try await ChunkedDownloader.download(retry.url, to: partial)
        }
        try await AudioPreparer.makeReadable(partial, destination: cached)
        return cached
    }

    /// Warms the cache for an upcoming track (best effort).
    static func prefetch(_ track: Track) {
        guard LocalStore.localAudio(for: track.id) == nil else { return }
        Task.detached(priority: .utility) {
            _ = try? await playableFile(for: track)
        }
    }
}

/// Downloads googlevideo URLs in ranged chunks (avoids server-side throttling of long single requests).
enum ChunkedDownloader {
    static let chunkSize: Int64 = 10 * 1024 * 1024

    static func download(_ url: URL, to destination: URL, progress: ((Double) -> Void)? = nil) async throws {
        let fm = FileManager.default
        try? fm.removeItem(at: destination)
        fm.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }

        var offset: Int64 = 0
        var total: Int64?
        repeat {
            try Task.checkCancellation()
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            let end = offset + chunkSize - 1
            request.setValue("bytes=\(offset)-\(end)", forHTTPHeaderField: "Range")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            guard http.statusCode == 206 || http.statusCode == 200 else {
                throw URLError(http.statusCode == 403 ? .userAuthenticationRequired : .badServerResponse)
            }
            if data.isEmpty { break }
            try handle.write(contentsOf: data)
            offset += Int64(data.count)

            if http.statusCode == 200 {
                total = offset // server ignored Range and sent everything
            } else if total == nil,
                      let range = http.value(forHTTPHeaderField: "Content-Range"),
                      let slash = range.lastIndex(of: "/"),
                      let t = Int64(range[range.index(after: slash)...]) {
                total = t
            }
            if let total, total > 0 { progress?(min(1, Double(offset) / Double(total))) }
        } while offset < (total ?? 0)

        guard offset > 0 else { throw URLError(.zeroByteResource) }
    }
}

/// YouTube serves fragmented MP4 (DASH). AVAudioFile can't always read those, so remux to a
/// regular .m4a container (passthrough, no re-encode) when necessary.
enum AudioPreparer {
    static func canOpen(_ url: URL) -> Bool {
        guard let file = try? AVAudioFile(forReading: url) else { return false }
        return file.length > 0
    }

    static func makeReadable(_ source: URL, destination: URL) async throws {
        let fm = FileManager.default
        try? fm.removeItem(at: destination)
        if canOpen(source) {
            try fm.moveItem(at: source, to: destination)
            return
        }
        let asset = AVURLAsset(url: source)
        var lastError: Error?
        for preset in [AVAssetExportPresetPassthrough, AVAssetExportPresetAppleM4A] {
            try? fm.removeItem(at: destination)
            guard let export = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            export.outputURL = destination
            export.outputFileType = .m4a
            export.shouldOptimizeForNetworkUse = false
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                export.exportAsynchronously { cont.resume() }
            }
            if export.status == .completed, canOpen(destination) {
                try? fm.removeItem(at: source)
                return
            }
            lastError = export.error
        }
        // Last resort: keep the original file; AVAudioFile may still read it on newer iOS.
        try? fm.removeItem(at: destination)
        try fm.moveItem(at: source, to: destination)
        if !canOpen(destination) {
            throw lastError ?? NSError(domain: "AudioPreparer", code: -1,
                                       userInfo: [NSLocalizedDescriptionKey: "Unsupported audio format"])
        }
    }
}
