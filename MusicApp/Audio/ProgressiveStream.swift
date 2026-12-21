import AVFoundation
import Foundation

/// Plays a song while it is still downloading: fetches the stream in growing ranges, decodes AAC
/// packets on demand and, once everything has arrived, stores the same cached file as before.
@MainActor
final class ProgressiveStream {
    let track: Track
    /// Called whenever new audio is available.
    var onUpdate: (() -> Void)?

    private(set) var isComplete = false
    /// Set when the download gave up; whatever arrived so far can still be played.
    var failure: Error?
    /// The regular cached file, available after the download finished.
    private(set) var finishedFile: URL?

    private var reader = FragmentedAACReader()
    private var converter: AVAudioConverter?
    private var inputFormat: AVAudioFormat?
    private(set) var format: AVAudioFormat?

    private var nextPacket = 0
    private var framesToDrop = 0

    private static let packetsPerBuffer = 43 // ≈ 1 s

    init(track: Track) { self.track = track }

    // MARK: Buffering state

    var duration: Double? { reader.duration }
    /// No more data is coming.
    var isEnded: Bool { isComplete || failure != nil }
    /// Every packet that will ever exist has been decoded.
    var isDrained: Bool { isEnded && nextPacket >= reader.availablePackets }

    /// Enough audio after the read position to play without an immediate stall.
    func canPlay(seconds: Double) -> Bool {
        guard let format else { return false }
        if isEnded { return true }
        let frames = (reader.availablePackets - nextPacket) * FragmentedAACReader.framesPerPacket
        return Double(frames) / format.sampleRate >= seconds
    }

    // MARK: Decoding

    func seek(toFrame frame: AVAudioFramePosition) {
        let size = FragmentedAACReader.framesPerPacket
        let target = Int(max(0, frame))
        // Decode one packet early: AAC needs the previous packet to reconstruct the next one.
        nextPacket = max(0, target / size - 1)
        framesToDrop = target - nextPacket * size
        converter?.reset()
    }

    /// Next ≈1 s of PCM, or nil when it hasn't been downloaded yet.
    func nextBuffer() -> AVAudioPCMBuffer? {
        guard let converter, let inputFormat, let format else { return nil }
        while true {
            let available = reader.availablePackets - nextPacket
            guard available > 0, available >= Self.packetsPerBuffer || isEnded else { return nil }
            let count = min(available, Self.packetsPerBuffer)
            let packets = (nextPacket..<(nextPacket + count)).map(reader.packet)
            nextPacket += count

            guard let output = Self.decode(packets, converter: converter, from: inputFormat, to: format) else { continue }
            let drop = min(framesToDrop, Int(output.frameLength))
            framesToDrop -= drop
            if drop == 0 { return output }
            if let trimmed = Self.trim(output, dropping: drop) { return trimmed }
        }
    }

    private static func decode(_ packets: [Data], converter: AVAudioConverter,
                               from input: AVAudioFormat, to output: AVAudioFormat) -> AVAudioPCMBuffer? {
        let total = packets.reduce(0) { $0 + $1.count }
        let compressed = AVAudioCompressedBuffer(format: input, packetCapacity: AVAudioPacketCount(packets.count),
                                                 maximumPacketSize: max(1, packets.map(\.count).max() ?? 1))
        guard total <= Int(compressed.byteCapacity), let descriptions = compressed.packetDescriptions else { return nil }
        var offset = 0
        for (i, packet) in packets.enumerated() {
            packet.copyBytes(to: compressed.data.advanced(by: offset).assumingMemoryBound(to: UInt8.self), count: packet.count)
            descriptions[i] = AudioStreamPacketDescription(mStartOffset: Int64(offset), mVariableFramesInPacket: 0,
                                                           mDataByteSize: UInt32(packet.count))
            offset += packet.count
        }
        compressed.packetCount = AVAudioPacketCount(packets.count)
        compressed.byteLength = UInt32(total)

        let capacity = AVAudioFrameCount((packets.count + 4) * FragmentedAACReader.framesPerPacket)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: pcm, error: &error) { _, inputStatus in
            if supplied { inputStatus.pointee = .noDataNow; return nil }
            supplied = true
            inputStatus.pointee = .haveData
            return compressed
        }
        guard status != .error, pcm.frameLength > 0 else { return nil }
        return pcm
    }

    private static func trim(_ buffer: AVAudioPCMBuffer, dropping drop: Int) -> AVAudioPCMBuffer? {
        let keep = Int(buffer.frameLength) - drop
        guard keep > 0, let source = buffer.floatChannelData,
              let out = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: AVAudioFrameCount(keep)),
              let target = out.floatChannelData else { return nil }
        for channel in 0..<Int(buffer.format.channelCount) {
            target[channel].update(from: source[channel] + drop, count: keep)
        }
        out.frameLength = AVAudioFrameCount(keep)
        return out
    }

    // MARK: Download

    /// Downloads the whole song, publishing audio on the way. Returns the finished cached file.
    func run() async throws -> URL {
        var url = try await StreamResolver.shared.resolve(track).url
        var total: Int?
        var chunk = 96 * 1024 // ≈ 6 s: small, so the first sound comes quickly
        var attempt = 0

        while total == nil || reader.data.count < total! {
            try Task.checkCancellation()
            do {
                let part = try await Self.fetch(url, from: reader.data.count, count: chunk)
                if let total, let size = part.total, size != total { throw URLError(.resourceUnavailable) }
                if part.isWholeFile && reader.data.count > 0 { throw URLError(.badServerResponse) }
                guard !part.data.isEmpty else { throw URLError(.zeroByteResource) }
                total = part.isWholeFile ? part.data.count : (part.total ?? total)
                guard total != nil else { throw URLError(.badServerResponse) }
                reader.append(part.data)
                prepareDecoder()
                attempt = 0
                chunk = min(chunk * 2, 1024 * 1024)
                if reader.data.count < total! { onUpdate?() }
            } catch {
                try Task.checkCancellation()
                attempt += 1
                // Nothing played yet → fail quickly like before; mid-song → ride out short dropouts.
                guard attempt <= (reader.data.isEmpty ? 1 : 5) else { throw error }
                if attempt > 1 { try await Task.sleep(nanoseconds: UInt64(attempt) * 1_000_000_000) }
                if (error as? URLError)?.code != .notConnectedToInternet {
                    // URL might have expired / been rejected: resolve again.
                    await StreamResolver.shared.forget(track)
                    if let fresh = try? await StreamResolver.shared.resolve(track) { url = fresh.url }
                }
            }
        }
        isComplete = true
        onUpdate?()

        let cached = AudioSource.cacheFile(for: track)
        try await Self.store(reader.data, at: cached)
        finishedFile = cached
        return cached
    }

    private func prepareDecoder() {
        guard converter == nil, reader.isReady else { return }
        var description = AudioStreamBasicDescription(
            mSampleRate: reader.sampleRate, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(FragmentedAACReader.framesPerPacket), mBytesPerFrame: 0,
            mChannelsPerFrame: reader.channels, mBitsPerChannel: 0, mReserved: 0)
        guard let input = AVAudioFormat(streamDescription: &description),
              let output = AVAudioFormat(standardFormatWithSampleRate: reader.sampleRate, channels: reader.channels),
              let converter = AVAudioConverter(from: input, to: output) else { return }
        converter.magicCookie = reader.cookie
        self.converter = converter
        inputFormat = input
        format = output
    }

    private struct Part: Sendable {
        let data: Data
        let total: Int?
        let isWholeFile: Bool
    }

    nonisolated private static func fetch(_ url: URL, from offset: Int, count: Int) async throws -> Part {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("bytes=\(offset)-\(offset + count - 1)", forHTTPHeaderField: "Range")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard http.statusCode == 206 || http.statusCode == 200 else {
            throw URLError(http.statusCode == 403 ? .userAuthenticationRequired : .badServerResponse)
        }
        let total = http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap { Int($0) }
        return Part(data: data, total: total, isWholeFile: http.statusCode == 200)
    }

    nonisolated private static func store(_ data: Data, at destination: URL) async throws {
        let partial = LocalStore.streamCache.appendingPathComponent("partial-\(UUID().uuidString).m4a")
        try data.write(to: partial)
        try await AudioPreparer.makeReadable(partial, destination: destination)
    }
}
