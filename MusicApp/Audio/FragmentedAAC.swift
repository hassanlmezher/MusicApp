import AVFoundation
import Foundation

/// Incremental reader for the fragmented MP4 (DASH) AAC audio that YouTube serves.
///
/// Bytes are appended as they arrive; complete AAC packets become available immediately, so
/// playback can start long before the whole song is on the device. Anything unexpected sets
/// `isUnsupported`, and the caller falls back to downloading the full file first.
struct FragmentedAACReader {
    private(set) var data = Data()
    private(set) var isUnsupported = false
    private(set) var sampleRate: Double = 0
    private(set) var channels: AVAudioChannelCount = 0
    /// ES descriptor handed to the decoder.
    private(set) var cookie = Data()
    /// Exact length from the segment index, when present.
    private(set) var duration: Double?
    /// Packets whose bytes have fully arrived.
    private(set) var availablePackets = 0

    static let framesPerPacket = 1024

    var isReady: Bool { sampleRate > 0 && !isUnsupported }

    /// Byte ranges of all packets announced so far (the last ones may still be downloading).
    private var packets: [Range<Int>] = []
    private var cursor = 0
    private var defaultSampleSize = 0

    mutating func append(_ bytes: Data) {
        data.append(bytes)
        parseBoxes()
        while availablePackets < packets.count, packets[availablePackets].upperBound <= data.count {
            availablePackets += 1
        }
    }

    func packet(_ index: Int) -> Data { data.subdata(in: packets[index]) }

    // MARK: Boxes

    private func u16(_ o: Int) -> Int { Int(data[o]) << 8 | Int(data[o + 1]) }
    private func u32(_ o: Int) -> Int { u16(o) << 16 | u16(o + 2) }
    private func u64(_ o: Int) -> Int { Int(truncatingIfNeeded: UInt64(u32(o)) << 32 | UInt64(u32(o + 4))) }
    private func type(_ o: Int) -> String { String(decoding: data[o..<(o + 4)], as: UTF8.self) }

    private mutating func parseBoxes() {
        while !isUnsupported, cursor + 16 <= data.count {
            var size = u32(cursor)
            var header = 8
            if size == 1 { size = u64(cursor + 8); header = 16 }
            guard size >= header, size < 1 << 32 else { isUnsupported = true; return }
            let body = (cursor + header)..<(cursor + size)

            switch type(cursor + 4) {
            case "moov":
                guard body.upperBound <= data.count else { return }
                parseMovie(body)
                if !isReady { isUnsupported = true }
            case "sidx":
                guard body.upperBound <= data.count else { return }
                parseIndex(body)
            case "moof":
                guard isReady else { isUnsupported = true; return }
                guard body.upperBound <= data.count else { return }
                parseFragment(body, start: cursor)
            case "mdat":
                // Audio before any header means this isn't a streamable layout.
                guard isReady, !packets.isEmpty else { isUnsupported = true; return }
            default: break
            }
            cursor += size
        }
    }

    private func children(of range: Range<Int>) -> [(type: String, body: Range<Int>)] {
        var out: [(String, Range<Int>)] = []
        var o = range.lowerBound
        while o + 8 <= range.upperBound {
            let size = u32(o)
            guard size >= 8, o + size <= range.upperBound else { break }
            out.append((type(o + 4), (o + 8)..<(o + size)))
            o += size
        }
        return out
    }

    private func child(_ path: [String], in range: Range<Int>) -> Range<Int>? {
        var r = range
        for name in path {
            guard let next = children(of: r).first(where: { $0.type == name }) else { return nil }
            r = next.body
        }
        return r
    }

    private mutating func parseMovie(_ body: Range<Int>) {
        // No `trex` → a regular (non-fragmented) MP4.
        guard children(of: body).filter({ $0.type == "trak" }).count == 1,
              let trex = child(["mvex", "trex"], in: body), trex.count >= 24,
              let stsd = child(["trak", "mdia", "minf", "stbl", "stsd"], in: body), stsd.count > 8,
              let entry = children(of: (stsd.lowerBound + 8)..<stsd.upperBound).first,
              entry.type == "mp4a", entry.body.count > 28,
              let esds = child(["esds"], in: (entry.body.lowerBound + 28)..<entry.body.upperBound), esds.count > 4
        else { return }
        defaultSampleSize = u32(trex.lowerBound + 16)
        parseDescriptor((esds.lowerBound + 4)..<esds.upperBound)
    }

    private mutating func parseDescriptor(_ range: Range<Int>) {
        var o = range.lowerBound
        func byte() -> Int? {
            guard o < range.upperBound else { return nil }
            defer { o += 1 }
            return Int(data[o])
        }
        /// Consumes a descriptor tag and its variable-length size.
        func open(_ tag: Int) -> Bool {
            guard byte() == tag else { return false }
            for _ in 0..<4 {
                guard let b = byte() else { return false }
                if b & 0x80 == 0 { return true }
            }
            return true
        }
        guard open(0x03) else { return }
        o += 2
        guard let flags = byte(), flags & 0xE0 == 0, open(0x04), byte() == 0x40 else { return }
        o += 12
        guard open(0x05), let a = byte(), let b = byte() else { return }

        let rates: [Double] = [96_000, 88_200, 64_000, 48_000, 44_100, 32_000]
        let objectType = a >> 3
        let rateIndex = (a & 7) << 1 | b >> 7
        let channelConfig = (b >> 3) & 0xF
        // Plain AAC-LC, 1024-frame packets, mono/stereo. Low rates may hide HE-AAC → fallback.
        guard objectType == 2, rates.indices.contains(rateIndex), (1...2).contains(channelConfig), b & 4 == 0 else { return }
        cookie = data.subdata(in: range)
        channels = AVAudioChannelCount(channelConfig)
        sampleRate = rates[rateIndex]
    }

    private mutating func parseIndex(_ body: Range<Int>) {
        let o = body.lowerBound
        guard body.count >= 24 else { return }
        let timescale = u32(o + 8)
        let list = o + (data[o] == 0 ? 20 : 28)
        guard timescale > 0, list + 4 <= body.upperBound else { return }
        let count = u16(list + 2)
        guard count > 0, list + 4 + count * 12 <= body.upperBound else { return }
        let total = (0..<count).reduce(0) { $0 + u32(list + 4 + $1 * 12 + 4) }
        duration = Double(total) / Double(timescale)
    }

    private mutating func parseFragment(_ body: Range<Int>, start: Int) {
        guard let traf = child(["traf"], in: body) else { isUnsupported = true; return }
        let boxes = children(of: traf)
        var base = start
        var defaultSize = defaultSampleSize
        if let tfhd = boxes.first(where: { $0.type == "tfhd" })?.body, tfhd.count >= 8 {
            let flags = u32(tfhd.lowerBound) & 0xFFFFFF
            let needed = 8 + (flags & 1 != 0 ? 8 : 0) + (flags & 2 != 0 ? 4 : 0)
                + (flags & 8 != 0 ? 4 : 0) + (flags & 0x10 != 0 ? 4 : 0)
            guard tfhd.count >= needed else { isUnsupported = true; return }
            var o = tfhd.lowerBound + 8
            if flags & 1 != 0 { base = u64(o); o += 8 }
            if flags & 2 != 0 { o += 4 }
            if flags & 8 != 0 { o += 4 }
            if flags & 0x10 != 0 { defaultSize = u32(o) }
        }
        var position = body.upperBound + 8 // right after the following mdat header
        for run in boxes where run.type == "trun" {
            guard run.body.count >= 8 else { isUnsupported = true; return }
            let flags = u32(run.body.lowerBound) & 0xFFFFFF
            let count = u32(run.body.lowerBound + 4)
            let stride = [0x100, 0x200, 0x400, 0x800].reduce(0) { $0 + (flags & $1 != 0 ? 4 : 0) }
            let prefix = 8 + (flags & 1 != 0 ? 4 : 0) + (flags & 4 != 0 ? 4 : 0)
            guard run.body.count >= prefix + count * stride else { isUnsupported = true; return }
            var o = run.body.lowerBound + 8
            if flags & 1 != 0 {
                position = base + Int(Int32(truncatingIfNeeded: u32(o)))
                o += 4
            }
            if flags & 4 != 0 { o += 4 }
            let sizeOffset = flags & 0x100 != 0 ? 4 : 0
            for _ in 0..<count {
                let size = flags & 0x200 != 0 ? u32(o + sizeOffset) : defaultSize
                guard size > 0, position >= 0 else { isUnsupported = true; return }
                packets.append(position..<(position + size))
                position += size
                o += stride
            }
        }
    }
}
