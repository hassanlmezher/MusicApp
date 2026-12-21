import AVFoundation
import Combine
import MediaPlayer
import SwiftUI // IndexSet-based remove(atOffsets:) / move(fromOffsets:toOffset:)
import UIKit

/// Fast-changing playback position lives in its own object so only views that
/// need it (scrubber, lyrics, mini-bar progress) re-render several times a second.
@MainActor
final class PlaybackClock: ObservableObject {
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0

    var progress: Double { duration > 0 ? min(1, currentTime / duration) : 0 }
}

/// Owns the AVAudioEngine graph (player → 7-band EQ → mixer), the queue,
/// the audio session, Now Playing info and remote (lock screen / AirPods) commands.
@MainActor
final class PlayerController: ObservableObject {
    static let shared = PlayerController()

    // MARK: Published state
    @Published private(set) var queue: [Track] = []
    @Published private(set) var currentIndex: Int?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published private(set) var shuffle = false
    /// +1 when moving forward in the queue, -1 when going back (drives artwork slide direction).
    @Published private(set) var transitionDirection = 1
    @Published var repeatMode: RepeatMode = .off {
        didSet { UserDefaults.standard.set(repeatMode.rawValue, forKey: "player.repeat") }
    }

    let clock = PlaybackClock()
    let equalizer = Equalizer()

    var current: Track? {
        guard let i = currentIndex, queue.indices.contains(i) else { return nil }
        return queue[i]
    }

    var upNext: [Track] {
        guard let i = currentIndex, i + 1 < queue.count else { return [] }
        return Array(queue[(i + 1)...])
    }

    // MARK: Engine
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private var connectedFormat: AVAudioFormat?
    private var file: AVAudioFile?
    /// Set instead of `file` while a song plays during its download.
    private var stream: ProgressiveStream?
    private var streamWaiting = false
    private var streamBuffers = 0
    private var streamFrames: AVAudioFramePosition = 0
    private var hasSource: Bool { file != nil || stream != nil }
    private var sampleRate: Double = 44_100
    private var seekFrame: AVAudioFramePosition = 0
    private var scheduleToken = 0
    private var loadGeneration = 0
    private var loadTask: Task<Void, Never>?
    private var timer: Timer?
    private var originalQueue: [Track] = []
    private var wasPlayingBeforeInterruption = false
    private var artworkImage: UIImage?
    private var artworkTrackID: String?

    private init() {
        repeatMode = UserDefaults.standard.string(forKey: "player.repeat").flatMap(RepeatMode.init(rawValue:)) ?? .off
        engine.attach(playerNode)
        engine.attach(equalizer.node)
        let format = engine.outputNode.inputFormat(forBus: 0)
        connect(format: AVAudioFormat(standardFormatWithSampleRate: format.sampleRate > 0 ? format.sampleRate : 44_100, channels: 2)!)
        configureSession()
        configureRemoteCommands()
        // A cover saved after playback started (download finished, backfill) → refresh the lock screen.
        _ = NotificationCenter.default.addObserver(forName: .artworkUpdated, object: nil, queue: .main) { [weak self] note in
            let id = note.userInfo?["id"] as? String
            Task { @MainActor [weak self] in
                guard let self, let track = self.current, track.id == id else { return }
                self.loadArtwork(for: track, keepCurrent: true)
            }
        }
        observeNotifications()
    }

    // MARK: - Queue API

    func play(_ tracks: [Track], startAt index: Int = 0, shuffled: Bool = false) {
        guard !tracks.isEmpty else { return }
        originalQueue = tracks
        if shuffled {
            var rest = tracks
            let first = rest.remove(at: shuffled ? Int.random(in: 0..<rest.count) : index)
            queue = [first] + rest.shuffled()
            shuffle = true
            load(index: 0)
        } else {
            queue = tracks
            shuffle = false
            load(index: max(0, min(index, tracks.count - 1)))
        }
    }

    func play(_ track: Track) {
        play([track])
    }

    func playNext(_ track: Track) {
        guard let i = currentIndex else { play(track); return }
        queue.insert(track, at: i + 1)
        originalQueue.append(track)
    }

    func addToQueue(_ track: Track) {
        guard currentIndex != nil else { play(track); return }
        queue.append(track)
        originalQueue.append(track)
    }

    func addToQueue(_ tracks: [Track]) {
        guard currentIndex != nil else { play(tracks); return }
        queue.append(contentsOf: tracks)
        originalQueue.append(contentsOf: tracks)
    }

    /// Indices are relative to `upNext`.
    func removeUpNext(at offsets: IndexSet) {
        guard let i = currentIndex else { return }
        let absolute = IndexSet(offsets.map { $0 + i + 1 })
        let removedIDs = Set(absolute.map { queue[$0].id })
        queue.remove(atOffsets: absolute)
        originalQueue.removeAll { removedIDs.contains($0.id) }
    }

    func moveUpNext(from source: IndexSet, to destination: Int) {
        guard let i = currentIndex else { return }
        var next = upNext
        next.move(fromOffsets: source, toOffset: destination)
        queue = Array(queue[...i]) + next
    }

    func jump(toUpNext offset: Int) {
        guard let i = currentIndex else { return }
        load(index: i + 1 + offset)
    }

    func toggleShuffle() {
        guard let current else { shuffle.toggle(); return }
        shuffle.toggle()
        if shuffle {
            originalQueue = queue
            var rest = queue
            rest.removeAll { $0.id == current.id }
            queue = [current] + rest.shuffled()
            currentIndex = 0
        } else {
            queue = originalQueue
            currentIndex = queue.firstIndex(where: { $0.id == current.id }) ?? 0
        }
    }

    func cycleRepeat() { repeatMode = repeatMode.next }

    // MARK: - Transport

    func togglePlayPause() { isPlaying ? pause() : resume() }

    func pause() {
        guard hasSource else { return }
        updateClock()
        playerNode.pause()
        engine.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func resume() {
        guard hasSource else {
            if let i = currentIndex { load(index: i) }
            return
        }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            if !engine.isRunning { try engine.start() }
            if !streamWaiting { playerNode.play() }
            isPlaying = true
            startTimer()
            updateNowPlaying()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func next() { advance(auto: false) }

    func previous() {
        guard let i = currentIndex else { return }
        if clock.currentTime > 3 || i == 0 {
            seek(to: 0)
        } else {
            load(index: i - 1)
        }
    }

    func seek(to time: Double) {
        adoptFinishedStream()
        guard hasSource else { return }
        let clamped = max(0, min(time, clock.duration - 0.5))
        let frame = AVAudioFramePosition(clamped * sampleRate)
        let resumeAfter = isPlaying
        scheduleToken += 1
        playerNode.stop()
        scheduleSource(from: frame)
        if resumeAfter && !streamWaiting {
            if !engine.isRunning { try? engine.start() }
            playerNode.play()
        }
        clock.currentTime = clamped
        updateNowPlaying()
    }

    func stop() {
        loadTask?.cancel()
        scheduleToken += 1
        playerNode.stop()
        engine.pause()
        file = nil
        clearStream()
        isPlaying = false
        isLoading = false
        stopTimer()
    }

    // MARK: - Loading

    private func load(index: Int) {
        guard queue.indices.contains(index) else { return }
        loadTask?.cancel()
        loadGeneration += 1
        let generation = loadGeneration
        transitionDirection = index >= (currentIndex ?? 0) ? 1 : -1
        scheduleToken += 1
        playerNode.stop()
        file = nil
        clearStream()
        currentIndex = index
        isLoading = true
        isPlaying = false
        errorMessage = nil
        let track = queue[index]
        clock.currentTime = 0
        clock.duration = track.duration
        updateNowPlaying()
        loadArtwork(for: track)

        loadTask = Task { [weak self] in
            do {
                let url: URL
                if let ready = await AudioSource.readyFile(for: track) {
                    url = ready
                } else {
                    // Not on the device: start playing as soon as the first seconds arrive.
                    let source = ProgressiveStream(track: track)
                    source.onUpdate = { [weak self, weak source] in
                        guard let self, let source, generation == self.loadGeneration else { return }
                        self.streamUpdated(source)
                    }
                    do {
                        url = try await source.run()
                    } catch {
                        // Already playing: finish what has been downloaded before reporting the problem.
                        if let self, generation == self.loadGeneration, !Task.isCancelled, self.stream === source {
                            if !source.isComplete { source.failure = error }
                            self.streamUpdated(source)
                            return
                        }
                        throw error
                    }
                    if let self, generation == self.loadGeneration, self.stream === source {
                        self.prefetchNext()
                        return
                    }
                }
                let audioFile = try AVAudioFile(forReading: url)
                guard let self, generation == self.loadGeneration, !Task.isCancelled else { return }
                self.start(file: audioFile)
                self.prefetchNext()
            } catch {
                guard let self, generation == self.loadGeneration, !Task.isCancelled else { return }
                await self.loadFailed(error, track: track, index: index, generation: generation)
            }
        }
    }

    private func loadFailed(_ error: Error, track: Track, index: Int, generation: Int) async {
        isLoading = false
        errorMessage = "\(track.title): \(error.localizedDescription)"
        // Skip unplayable tracks automatically (e.g. not downloaded while offline).
        if index + 1 < queue.count {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if generation == loadGeneration { load(index: index + 1) }
        }
    }

    // MARK: - Progressive playback

    private func clearStream() {
        stream = nil
        streamWaiting = false
    }

    /// New audio arrived (or the download ended) for the current song.
    private func streamUpdated(_ source: ProgressiveStream) {
        if stream == nil {
            guard file == nil, source.canPlay(seconds: 3) else { return }
            start(stream: source)
        } else if stream === source {
            if streamWaiting {
                guard source.canPlay(seconds: 5) else { return }
                streamWaiting = false
                isLoading = false
                fillStream()
                if isPlaying && !streamWaiting && stream != nil {
                    if !engine.isRunning { try? engine.start() }
                    if engine.isRunning { playerNode.play() }
                    updateNowPlaying()
                }
            } else {
                fillStream()
            }
        }
    }

    private func start(stream source: ProgressiveStream) {
        guard let format = source.format else { return }
        stream = source
        sampleRate = format.sampleRate
        if let exact = source.duration { clock.duration = exact }
        if connectedFormat != format {
            engine.stop()
            connect(format: format)
        }
        scheduleStream(from: 0)
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
            }
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
            return
        }
        playerNode.play()
        isLoading = false
        isPlaying = true
        startTimer()
        updateNowPlaying()
        if let track = current { LibraryStore.shared.markPlayed(track) }
    }

    private func scheduleSource(from frame: AVAudioFramePosition) {
        if let file { schedule(file: file, from: frame) } else { scheduleStream(from: frame) }
    }

    /// Restarts the buffer chain at `frame`; the player node must be stopped.
    private func scheduleStream(from frame: AVAudioFramePosition) {
        guard let stream else { return }
        scheduleToken += 1
        seekFrame = max(0, frame)
        streamBuffers = 0
        streamFrames = 0
        stream.seek(toFrame: seekFrame)
        streamWaiting = !stream.canPlay(seconds: 1)
        isLoading = streamWaiting
        if !streamWaiting { fillStream() }
    }

    /// Keeps about 12 s of decoded audio queued on the player node.
    private func fillStream() {
        guard let stream, !streamWaiting else { return }
        let token = scheduleToken
        while streamBuffers < 12, let buffer = stream.nextBuffer() {
            streamBuffers += 1
            streamFrames += AVAudioFramePosition(buffer.frameLength)
            playerNode.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, token == self.scheduleToken else { return }
                    self.streamBuffers -= 1
                    self.fillStream()
                }
            }
        }
        guard streamBuffers == 0 else { return }
        if stream.isDrained {
            if let error = stream.failure, let track = current, let index = currentIndex {
                let generation = loadGeneration
                scheduleToken += 1
                playerNode.stop()
                file = nil
                clearStream()
                isPlaying = false
                updateNowPlaying()
                Task { await loadFailed(error, track: track, index: index, generation: generation) }
            } else {
                Task { @MainActor [weak self] in self?.segmentFinished(token: token) }
            }
        } else {
            // Playback caught up with the download: hold the position until more audio arrives.
            let position = seekFrame + streamFrames
            playerNode.stop()
            scheduleStream(from: position)
            clock.currentTime = min(Double(position) / sampleRate, clock.duration)
        }
    }

    /// Once the download is stored, seeks and replays use the cached file like any other song.
    private func adoptFinishedStream() {
        guard let url = stream?.finishedFile, let audioFile = try? AVAudioFile(forReading: url) else { return }
        clearStream()
        isLoading = false
        file = audioFile
        sampleRate = audioFile.processingFormat.sampleRate
        clock.duration = Double(audioFile.length) / sampleRate
        if connectedFormat != audioFile.processingFormat {
            scheduleToken += 1
            playerNode.stop()
            engine.stop()
            connect(format: audioFile.processingFormat)
        }
    }

    private func start(file: AVAudioFile) {
        self.file = file
        sampleRate = file.processingFormat.sampleRate
        clock.duration = Double(file.length) / sampleRate
        if connectedFormat != file.processingFormat {
            engine.stop()
            connect(format: file.processingFormat)
        }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
            }
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
            return
        }
        schedule(file: file, from: 0)
        playerNode.play()
        isLoading = false
        isPlaying = true
        startTimer()
        updateNowPlaying()
        if let track = current { LibraryStore.shared.markPlayed(track) }
    }

    private func connect(format: AVAudioFormat) {
        engine.disconnectNodeOutput(playerNode)
        engine.disconnectNodeOutput(equalizer.node)
        engine.connect(playerNode, to: equalizer.node, format: format)
        engine.connect(equalizer.node, to: engine.mainMixerNode, format: format)
        connectedFormat = format
    }

    private func schedule(file: AVAudioFile, from frame: AVAudioFramePosition) {
        scheduleToken += 1
        let token = scheduleToken
        let start = max(0, min(frame, file.length))
        let remaining = AVAudioFrameCount(max(0, file.length - start))
        seekFrame = start
        guard remaining > 0 else {
            Task { @MainActor [weak self] in self?.segmentFinished(token: token) }
            return
        }
        playerNode.scheduleSegment(file, startingFrame: start, frameCount: remaining, at: nil,
                                   completionCallbackType: .dataPlayedBack) { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in self?.segmentFinished(token: token) }
        }
    }

    private func segmentFinished(token: Int) {
        guard token == scheduleToken, hasSource else { return }
        advance(auto: true)
    }

    private func advance(auto: Bool) {
        guard let i = currentIndex else { return }
        if auto && repeatMode == .one {
            seek(to: 0)
            if !isPlaying { resume() }
            return
        }
        var nextIndex = i + 1
        // While offline, skip tracks that aren't downloaded.
        if !NetworkMonitor.shared.isOnline {
            while nextIndex < queue.count && !LocalStore.isDownloaded(queue[nextIndex].id) { nextIndex += 1 }
        }
        if nextIndex < queue.count {
            load(index: nextIndex)
        } else if repeatMode == .all, !queue.isEmpty {
            load(index: 0)
        } else if auto {
            // End of queue: rewind and stop.
            isPlaying = false
            scheduleToken += 1
            playerNode.stop()
            adoptFinishedStream()
            scheduleSource(from: 0)
            clock.currentTime = 0
            stopTimer()
            updateNowPlaying()
        }
    }

    private func prefetchNext() {
        guard NetworkMonitor.shared.isOnline, let i = currentIndex, i + 1 < queue.count else { return }
        AudioSource.prefetch(queue[i + 1])
    }

    // MARK: - Clock

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.updateClock() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func updateClock() {
        guard isPlaying,
              let nodeTime = playerNode.lastRenderTime,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime) else { return }
        let t = Double(seekFrame + playerTime.sampleTime) / playerTime.sampleRate
        clock.currentTime = max(0, min(t, clock.duration))
    }

    // MARK: - Audio session & interruptions

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
        } catch {
            try? session.setCategory(.playback, mode: .default)
        }
        try? session.setActive(true)
    }

    private func observeNotifications() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let info = note.userInfo
            Task { @MainActor [weak self] in self?.handleInterruption(info) }
        }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let info = note.userInfo
            Task { @MainActor [weak self] in self?.handleRouteChange(info) }
        }
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.handleEngineConfigurationChange() }
        }
        nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.configureSession()
                self?.handleEngineConfigurationChange()
            }
        }
    }

    private func handleInterruption(_ info: [AnyHashable: Any]?) {
        guard let raw = info?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            wasPlayingBeforeInterruption = isPlaying
            if isPlaying { pause() }
        case .ended:
            let opts = (info?[AVAudioSessionInterruptionOptionKey] as? UInt).map { AVAudioSession.InterruptionOptions(rawValue: $0) } ?? []
            if wasPlayingBeforeInterruption && opts.contains(.shouldResume) { resume() }
        @unknown default: break
        }
    }

    private func handleRouteChange(_ info: [AnyHashable: Any]?) {
        guard let raw = info?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        if reason == .oldDeviceUnavailable && isPlaying {
            pause() // headphones unplugged / AirPods removed
        }
    }

    private func handleEngineConfigurationChange() {
        guard let format = file?.processingFormat ?? stream?.format else { return }
        let position = clock.currentTime
        let resumeAfter = isPlaying
        connect(format: format)
        do {
            engine.prepare()
            try engine.start()
        } catch { return }
        scheduleToken += 1
        playerNode.stop()
        scheduleSource(from: AVAudioFramePosition(position * sampleRate))
        if resumeAfter {
            if !streamWaiting { playerNode.play() }
        } else {
            engine.pause()
        }
    }

    // MARK: - Now Playing / remote commands

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let time = e.positionTime
            Task { @MainActor in self?.seek(to: time) }
            return .success
        }
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
    }

    private func updateNowPlaying() {
        guard let track = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: clock.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: clock.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let image = artworkImage, artworkTrackID == track.id {
            info[MPMediaItemPropertyArtwork] = Self.makeArtwork(image)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Non-isolated so the request handler can be called from MediaPlayer's background queue.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }

    private func loadArtwork(for track: Track, keepCurrent: Bool = false) {
        if !keepCurrent {
            artworkImage = nil
            artworkTrackID = nil
        }
        Task { [weak self] in
            let image = await ImageLoader.shared.artwork(for: track, large: true)
            guard let self, self.current?.id == track.id, let image else { return }
            self.artworkImage = image
            self.artworkTrackID = track.id
            self.updateNowPlaying()
        }
    }
}
