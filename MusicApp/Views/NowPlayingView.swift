import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var ui: UIState
    @ObservedObject private var sleep = SleepTimer.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var ns
    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var showEQ = false
    @State private var showCar = false
    @State private var showSleep = false
    @State private var palette: [Color] = []
    /// Drives the expand / collapse morph: artwork grows out of the mini player, controls rise in.
    @State private var presented = false

    // Interactive dismiss
    @State private var dragOffset: CGFloat = 0
    // Artwork swipe-to-skip
    @State private var artDrag: CGFloat = 0
    @State private var dragAxis: Axis?

    private var dragProgress: CGFloat { min(1, dragOffset / 400) }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                AmbientBackground(colors: palette)

                if let track = player.current {
                    VStack(spacing: 0) {
                        header
                            .contentShape(Rectangle())
                            .gesture(dismissDrag)

                        if showLyrics {
                            compactHeader(track)
                                .padding(.horizontal, 24)
                                .padding(.top, 10)
                                .transition(.opacity)
                            LyricsView(track: track, clock: player.clock)
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        } else {
                            artwork(track)
                                .frame(maxHeight: .infinity)
                            titleRow(track)
                                .padding(.horizontal, 24)
                                .rise(presented, order: 0)
                                .transition(.opacity)
                        }

                        VStack(spacing: 0) {
                            WaveformScrubber(trackID: track.id, clock: player.clock, isPlaying: player.isPlaying) {
                                player.seek(to: $0)
                            }
                            .padding(.horizontal, 24)
                            .padding(.top, 14)
                            .rise(presented, order: 1)
                            transport
                                .padding(.top, 4)
                                .rise(presented, order: 2)
                            chipRow
                                .padding(.top, 14)
                                .rise(presented, order: 3)
                            upNextHandle
                                .padding(.top, 12)
                                .padding(.bottom, geo.safeAreaInsets.bottom > 0 ? 2 : 12)
                        }
                        .contentShape(Rectangle())
                        .gesture(dismissDrag)
                    }
                    .padding(.top, geo.safeAreaInsets.top)
                    .padding(.bottom, geo.safeAreaInsets.bottom)
                } else {
                    VStack(spacing: 12) {
                        header
                        Spacer()
                        EmptyStateView(symbol: "music.note", title: "Nothing playing", message: "Pick a song to start listening.")
                        Spacer()
                    }
                    .padding(.top, geo.safeAreaInsets.top)
                }
            }
            .background(Theme.background)
            .clipShape(RoundedRectangle(cornerRadius: dragOffset > 0 ? min(48, 14 + dragOffset / 6) : 0, style: .continuous))
            .scaleEffect(1 - dragProgress * 0.07, anchor: .top)
            .offset(y: dragOffset)
            .shadow(color: .black.opacity(dragOffset > 0 ? 0.5 : 0), radius: 30)
            .ignoresSafeArea()
        }
        .background(Color.black.opacity(0.55 * (1 - dragProgress)).ignoresSafeArea())
        .sheet(isPresented: $showQueue) {
            QueueView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showEQ) {
            EqualizerView(eq: player.equalizer)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showCar) { CarModeView() }
        .confirmationDialog("Sleep timer", isPresented: $showSleep, titleVisibility: .visible) {
            ForEach([5, 15, 30, 45, 60], id: \.self) { m in
                Button("\(m) minutes") { setSleep(.minutes(m)) }
            }
            Button("End of song") { setSleep(.endOfTrack) }
            if sleep.isActive {
                Button("Turn off timer", role: .destructive) { setSleep(.off) }
            }
        } message: {
            Text(sleep.isActive ? "Music pauses in \(sleep.shortLabel)." : "Pause the music after a while.")
        }
        .task(id: player.current?.id) {
            await refreshPalette()
        }
        .onReceive(NotificationCenter.default.publisher(for: .artworkUpdated)) { note in
            // A sharper offline cover was just saved: re-extract the background colours from it.
            guard note.userInfo?["id"] as? String == player.current?.id else { return }
            Task { await refreshPalette() }
        }
        .onAppear {
            if reduceMotion { presented = true } else { withAnimation(Motion.sheet) { presented = true } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nowPlaying")
    }

    /// Colours for the adaptive background, extracted from the local cover when there is one (works offline).
    private func refreshPalette() async {
        guard let track = player.current else { return }
        let colors = await ImageLoader.shared.palette(for: track)
        guard !colors.isEmpty || palette.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.9)) { palette = colors }
    }

    /// Collapses back into the mini player: the artwork shrinks while the sheet slides down.
    private func close() {
        Haptics.soft()
        withAnimation(Motion.sheet) { presented = false }
        ui.showPlayer = false
    }

    private func setSleep(_ mode: SleepTimer.Mode) {
        withAnimation(Motion.snappy) { sleep.set(mode, player: player) }
        switch mode {
        case .off: ui.show("Sleep timer off", symbol: "moon.zzz")
        case .minutes(let m): ui.show("Pausing in \(m) minutes", symbol: "moon.fill")
        case .endOfTrack: ui.show("Pausing after this song", symbol: "moon.fill")
        }
    }

    // MARK: Gestures

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { v in
                guard v.translation.height > 0, abs(v.translation.height) > abs(v.translation.width) else { return }
                dragOffset = v.translation.height
            }
            .onEnded { v in finishDismissDrag(v) }
    }

    private func finishDismissDrag(_ v: DragGesture.Value) {
        if dragOffset > 150 || (dragOffset > 20 && v.predictedEndTranslation.height > 450) {
            close()
        } else {
            withAnimation(Motion.bouncy) { dragOffset = 0 }
        }
    }

    private var artworkGesture: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { v in
                if dragAxis == nil {
                    dragAxis = abs(v.translation.width) > abs(v.translation.height) ? .horizontal : .vertical
                }
                if dragAxis == .horizontal {
                    artDrag = v.translation.width
                } else if v.translation.height > 0 {
                    dragOffset = v.translation.height
                }
            }
            .onEnded { v in
                defer { dragAxis = nil }
                if dragAxis == .horizontal {
                    let w = v.translation.width
                    let predicted = v.predictedEndTranslation.width
                    if w < -90 || predicted < -260 {
                        Haptics.tap()
                        player.next()
                    } else if w > 90 || predicted > 260 {
                        Haptics.tap()
                        player.previous()
                    }
                    withAnimation(Motion.bouncy) { artDrag = 0 }
                } else {
                    finishDismissDrag(v)
                }
            }
    }

    // MARK: Pieces

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                close()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.12)))
            }
            .buttonStyle(PressableStyle(scale: 0.85))
            .accessibilityIdentifier("closePlayer")
            .accessibilityLabel("Close player")

            Spacer()

            ChipButton(symbol: nil, title: "Queue") { showQueue = true }
                .accessibilityIdentifier("queueButton")
            ChipButton(symbol: nil, title: "Lyrics", active: showLyrics) {
                withAnimation(Motion.smooth) { showLyrics.toggle() }
            }
            .accessibilityIdentifier("lyricsButton")

            if let track = player.current {
                TrackMenu(track: track) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.12)))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    private func artwork(_ track: Track) -> some View {
        GeometryReader { geo in
            let side = max(120, min(geo.size.width - 48, geo.size.height - 28))
            let playing = player.isPlaying || player.isLoading
            ZStack {
                // Coloured glow under the cover. Blur is static; only scale + opacity animate,
                // so the "lifted while playing / resting while paused" change stays cheap.
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(palette.first ?? .black)
                    .frame(width: side, height: side)
                    .blur(radius: 38)
                    .scaleEffect(playing ? 0.94 : 0.72)
                    .offset(y: playing ? 26 : 10)
                    .opacity(playing ? 0.75 : 0.28)
                ArtworkView(track: track, large: true, cornerRadius: 22)
                    .frame(width: side, height: side)
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.1)))
                    .matchedGeometryEffect(id: "artwork-\(track.id)", in: ns)
                    .shadow(color: .black.opacity(0.35), radius: 12, y: 8)
                    .id(track.id)
                    .transition(artworkTransition)
                    .overlay {
                        if player.isLoading {
                            ZStack {
                                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.black.opacity(0.35))
                                ProgressView().controlSize(.large).tint(.white)
                            }
                            .frame(width: side, height: side)
                            .transition(.opacity)
                        }
                    }
            }
            .scaleEffect(playing ? 1 : 0.86)
            // Expand / collapse: grows out of (and back into) the mini player at the bottom.
            .scaleEffect(presented ? 1 : 0.16, anchor: .bottomLeading)
            .opacity(presented ? 1 : 0.6)
            .offset(x: artDrag)
            .rotation3DEffect(.degrees(reduceMotion ? 0 : Double(artDrag / 18)), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .opacity(1 - min(0.5, abs(artDrag) / 500))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(Motion.bouncy, value: player.isPlaying)
            .animation(Motion.smooth, value: track.id)
            .animation(Motion.fade, value: player.isLoading)
            .contentShape(Rectangle())
            .gesture(artworkGesture)
            .onTapGesture(count: 2) {
                Haptics.tap()
                player.togglePlayPause()
            }
        }
        .accessibilityIdentifier("artwork")
    }

    private var artworkTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let forward = player.transitionDirection >= 0
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity).combined(with: .scale(scale: 0.9)),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity).combined(with: .scale(scale: 0.9))
        )
    }

    private func compactHeader(_ track: Track) -> some View {
        HStack(spacing: 14) {
            ArtworkView(track: track, cornerRadius: 10)
                .frame(width: 58, height: 58)
                .matchedGeometryEffect(id: "artwork-\(track.id)", in: ns)
                .shadow(color: .black.opacity(0.4), radius: 10, y: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.display(22)).lineLimit(1)
                Text(track.artist).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            HeartButton(track: track, size: 20)
        }
    }

    private func titleRow(_ track: Track) -> some View {
        HStack(alignment: .center, spacing: 4) {
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.display(30))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .id("title-\(track.id)")
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                HStack(spacing: 5) {
                    Image(systemName: "person.crop.square.fill").font(.system(size: 12))
                    Text(track.artist).lineLimit(1)
                    if track.explicit {
                        Text("E").font(.system(size: 9, weight: .heavy))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Color.white.opacity(0.25), in: RoundedRectangle(cornerRadius: 3))
                    }
                }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
                .id("artist-\(track.id)")
                .transition(.opacity)
            }
            .animation(Motion.smooth, value: track.id)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("nowPlayingTitle")
            Spacer(minLength: 8)
            Button {
                Haptics.tap()
                ui.playlistSheet = TrackBatch(tracks: [track])
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 21, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.8))
            .accessibilityLabel("Add to playlist")
            HeartButton(track: track, size: 23)
        }
    }

    private var transport: some View {
        HStack(spacing: 0) {
            ToggleIconButton(symbol: "shuffle", isOn: player.shuffle, size: 17) {
                Haptics.selection()
                withAnimation(Motion.snappy) { player.toggleShuffle() }
            }
            .accessibilityLabel("Shuffle")
            Spacer(minLength: 0)
            SkipButton(symbol: "gobackward.10") { player.seek(to: max(0, player.clock.currentTime - 10)) }
                .accessibilityLabel("Back 10 seconds")
            Spacer(minLength: 0)
            NudgeButton(symbol: "backward.end.fill", direction: -1) { player.previous() }
                .accessibilityLabel("Previous")
            Spacer(minLength: 0)
            Button {
                Haptics.medium()
                player.togglePlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(.white)
                        .frame(width: 70, height: 70)
                        .shadow(color: (palette.first ?? Theme.accent).opacity(0.55), radius: 22, y: 8)
                    if player.isLoading {
                        ProgressView().tint(.black).transition(.opacity)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.black)
                            .offset(x: player.isPlaying ? 0 : 2)
                            .symbolMorph()
                    }
                }
                .animation(Motion.snappy, value: player.isLoading)
            }
            .buttonStyle(PressableStyle(scale: 0.9))
            .accessibilityIdentifier("playPause")
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            Spacer(minLength: 0)
            NudgeButton(symbol: "forward.end.fill", direction: 1) { player.next() }
                .accessibilityLabel("Next")
            Spacer(minLength: 0)
            SkipButton(symbol: "goforward.10") { player.seek(to: min(player.clock.duration, player.clock.currentTime + 10)) }
                .accessibilityLabel("Forward 10 seconds")
            Spacer(minLength: 0)
            ToggleIconButton(symbol: player.repeatMode.symbol, isOn: player.repeatMode != .off, size: 17) {
                Haptics.selection()
                withAnimation(Motion.snappy) { player.cycleRepeat() }
            }
            .accessibilityLabel("Repeat")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
    }

    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ChipButton(symbol: sleep.isActive ? "moon.fill" : "moon", title: sleep.shortLabel, active: sleep.isActive) {
                    showSleep = true
                }
                .accessibilityIdentifier("sleepButton")
                EQChip(eq: player.equalizer) { showEQ = true }
                    .accessibilityIdentifier("eqButton")
                ChipButton(symbol: "car.fill", title: "Car") { showCar = true }
                    .accessibilityIdentifier("carButton")
                DevicesChip()
                if let track = player.current {
                    let offline = LocalStore.isDownloaded(track.id)
                    HStack(spacing: 5) {
                        Image(systemName: offline ? "arrow.down.circle.fill" : "dot.radiowaves.left.and.right")
                            .font(.system(size: 10, weight: .bold))
                        Text(offline ? "AAC · Offline" : "AAC · Stream")
                            .font(.system(size: 11, weight: .bold).monospaced())
                    }
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .overlay(Capsule().stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    DownloadButton(track: track, size: 22)
                        .frame(width: 34, height: 34)
                }
            }
            .padding(.horizontal, 24)
        }
    }

    private var upNextHandle: some View {
        Button {
            Haptics.selection()
            showQueue = true
        } label: {
            VStack(spacing: 4) {
                Capsule().fill(Color.white.opacity(0.35)).frame(width: 34, height: 4)
                Group {
                    if let next = player.upNext.first {
                        Text("Up next · ").foregroundColor(.white.opacity(0.5)) + Text(next.title).foregroundColor(.white.opacity(0.85))
                    } else {
                        Text("Queue").foregroundStyle(.white.opacity(0.5))
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 40)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { v in
            if v.translation.height < -24 { Haptics.selection(); showQueue = true }
        })
    }
}

/// ±10 second skip button.
private struct SkipButton: View {
    let symbol: String
    let action: () -> Void
    @State private var spin = false

    var body: some View {
        Button {
            Haptics.tap()
            action()
            withAnimation(.easeOut(duration: 0.12)) { spin = true }
            withAnimation(Motion.bouncy.delay(0.12)) { spin = false }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .semibold))
                .rotationEffect(.degrees(spin ? (symbol.hasPrefix("go") && symbol.contains("forward") ? 28 : -28) : 0))
                .frame(width: 40, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.82))
    }
}

private struct EQChip: View {
    @ObservedObject var eq: Equalizer
    let action: () -> Void

    var body: some View {
        let on = eq.enabled && eq.preset != .flat
        ChipButton(symbol: "slider.vertical.3", title: on ? (eq.preset?.name ?? "Custom") : "EQ", active: on, action: action)
            .accessibilityLabel("Equalizer")
    }
}

// MARK: - Buttons

struct ToggleIconButton: View {
    let symbol: String
    var isOn: Bool
    var size: CGFloat = 20
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.6)))
                .symbolMorph()
                .frame(width: 36, height: 36)
                .background(Circle().fill(Theme.accent.opacity(isOn ? 0.16 : 0)))
                .animation(Motion.snappy, value: isOn)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.82))
    }
}

/// Transport button that nudges in its direction when tapped.
struct NudgeButton: View {
    let symbol: String
    let direction: CGFloat
    let action: () -> Void
    @State private var nudge = false

    var body: some View {
        Button {
            Haptics.tap()
            action()
            withAnimation(.easeOut(duration: 0.1)) { nudge = true }
            withAnimation(Motion.bouncy.delay(0.1)) { nudge = false }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .semibold))
                .offset(x: nudge ? direction * 8 : 0)
                .frame(width: 46, height: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.82))
    }
}

// MARK: - Scrubber

struct Scrubber: View {
    @ObservedObject var clock: PlaybackClock
    var onSeek: (Double) -> Void

    @State private var dragging = false
    @State private var dragValue: Double = 0

    private var shown: Double { dragging ? dragValue : clock.currentTime }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let width = geo.size.width
                let fraction = clock.duration > 0 ? min(1, max(0, shown / clock.duration)) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2))
                    Capsule().fill(Color.white.opacity(dragging ? 1 : 0.85)).frame(width: width * fraction)
                }
                .frame(height: dragging ? 10 : 5)
                .scaleEffect(x: dragging ? 1.03 : 1, y: 1)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            if !dragging { Haptics.soft() }
                            dragging = true
                            dragValue = max(0, min(1, v.location.x / width)) * clock.duration
                        }
                        .onEnded { _ in
                            onSeek(dragValue)
                            Haptics.tap()
                            dragging = false
                        }
                )
                .animation(Motion.snappy, value: dragging)
            }
            .frame(height: 24)
            .accessibilityElement()
            .accessibilityLabel("Playback position")
            .accessibilityValue("\(shown.mmss) of \(clock.duration.mmss)")
            .accessibilityIdentifier("scrubber")

            HStack {
                Text(shown.mmss)
                Spacer()
                Text("-" + max(0, clock.duration - shown).mmss)
            }
            .font(.caption.monospacedDigit().weight(.medium))
            .foregroundStyle(dragging ? .primary : .secondary)
            .offset(y: dragging ? 4 : 0)
            .animation(Motion.snappy, value: dragging)
        }
    }
}

// MARK: - Lyrics

struct LyricsView: View {
    let track: Track
    @ObservedObject var clock: PlaybackClock
    @EnvironmentObject private var player: PlayerController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var lyrics: Lyrics?
    @State private var loading = true
    private static let skeletonWidths: [CGFloat] = [260, 200, 280, 150, 240, 190]

    private var activeIndex: Int? {
        guard let lines = lyrics?.synced, !lines.isEmpty else { return nil }
        let t = clock.currentTime + 0.3
        return lines.lastIndex { $0.time <= t }
    }

    /// True during intros and long instrumental gaps.
    private var inGap: Bool {
        guard let lines = lyrics?.synced, !lines.isEmpty else { return false }
        guard let i = activeIndex else { return lines[0].time - clock.currentTime > 2.5 }
        return lines[i].text.isEmpty && (i + 1 < lines.count ? lines[i + 1].time - clock.currentTime > 2.5 : false)
    }

    var body: some View {
        Group {
            if loading {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(0..<Self.skeletonWidths.count, id: \.self) { i in
                        Capsule().fill(Color.white.opacity(0.1)).frame(width: Self.skeletonWidths[i], height: 22)
                    }
                }
                .shimmer()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
            } else if let lyrics, !lyrics.synced.isEmpty {
                synced(lyrics.synced)
            } else if let plain = lyrics?.plain, !plain.isEmpty {
                ScrollView(showsIndicators: false) {
                    Text(plain)
                        .font(.system(size: 24, weight: .bold))
                        .lineSpacing(8)
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(28)
                }
            } else {
                EmptyStateView(symbol: lyrics?.instrumental == true ? "pianokeys" : "text.quote",
                               title: lyrics?.instrumental == true ? "Instrumental" : "No lyrics yet",
                               message: lyrics?.instrumental == true ? "Just vibes." : "Lyrics aren't available for this song.")
                    .frame(maxHeight: .infinity)
            }
        }
        .task(id: track.id) {
            loading = true
            lyrics = await LyricsService.shared.lyrics(for: track)
            withAnimation(Motion.fade) { loading = false }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lyricsView")
    }

    private func synced(_ lines: [LyricLine]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    Color.clear.frame(height: 90).id(-1)
                    BreathingDots(active: inGap && activeIndex == nil)
                    ForEach(lines) { line in
                        let active = line.id == activeIndex
                        let distance = abs(line.id - (activeIndex ?? 0))
                        Group {
                            if line.text.isEmpty {
                                BreathingDots(active: active && inGap)
                            } else {
                                Text(line.text)
                                    .font(.system(size: 30, weight: .heavy))
                                    .foregroundStyle(.white.opacity(active ? 1 : 0.32))
                                    .scaleEffect(active ? 1 : 0.95, anchor: .leading)
                                    .blur(radius: active || reduceMotion ? 0 : min(2, Double(distance) * 0.5))
                                    .shadow(color: .white.opacity(active ? 0.25 : 0), radius: 12)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .id(line.id)
                        .onTapGesture {
                            Haptics.selection()
                            player.seek(to: line.time)
                        }
                        .animation(Motion.smooth, value: active)
                    }
                    Color.clear.frame(height: 260)
                }
                .padding(.horizontal, 28)
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                         .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .onChange(of: activeIndex) { idx in
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.9)) {
                    proxy.scrollTo(idx ?? -1, anchor: UnitPoint(x: 0.5, y: 0.3))
                }
            }
            .onAppear {
                proxy.scrollTo(activeIndex ?? -1, anchor: UnitPoint(x: 0.5, y: 0.3))
            }
        }
    }
}

/// Three pulsing dots shown during instrumental gaps.
struct BreathingDots: View {
    var active: Bool
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(.white)
                    .frame(width: 10, height: 10)
                    .scaleEffect(active && pulse ? 1.25 : 0.8)
                    .opacity(active ? (pulse ? 1 : 0.5) : 0.25)
                    .animation(active ? .easeInOut(duration: 0.7).repeatForever().delay(Double(i) * 0.2) : .default, value: pulse)
            }
        }
        .frame(height: active ? 24 : 0)
        .opacity(active ? 1 : 0)
        .animation(Motion.smooth, value: active)
        .onAppear { pulse = true }
    }
}

// MARK: - Queue

struct QueueView: View {
    @EnvironmentObject private var player: PlayerController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let current = player.current {
                    Section {
                        HStack(spacing: 12) {
                            ArtworkView(track: current, cornerRadius: 8).frame(width: 52, height: 52)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(current.title).font(.body.weight(.semibold)).foregroundStyle(Theme.accent).lineLimit(1)
                                Text(current.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            NowPlayingBars(animating: player.isPlaying).frame(width: 16, height: 14)
                        }
                        .listRowBackground(Color.white.opacity(0.06))
                    } header: { Text("Now Playing") }
                }
                Section {
                    if player.upNext.isEmpty {
                        Text("Nothing queued. Use “Play Next” on any song.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(Array(player.upNext.enumerated()), id: \.offset) { offset, track in
                        HStack(spacing: 12) {
                            ArtworkView(track: track, cornerRadius: 6).frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title).lineLimit(1)
                                Text(track.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if LocalStore.isDownloaded(track.id) {
                                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent).font(.footnote)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Haptics.selection()
                            player.jump(toUpNext: offset)
                        }
                        .listRowBackground(Color.clear)
                    }
                    .onDelete { player.removeUpNext(at: $0) }
                    .onMove { player.moveUpNext(from: $0, to: $1) }
                } header: {
                    HStack {
                        Text("Up Next")
                        Spacer()
                        Button { withAnimation(Motion.snappy) { player.toggleShuffle() } } label: {
                            Image(systemName: "shuffle").foregroundStyle(player.shuffle ? Theme.accent : .secondary)
                        }
                        Button { withAnimation(Motion.snappy) { player.cycleRepeat() } } label: {
                            Image(systemName: player.repeatMode.symbol)
                                .foregroundStyle(player.repeatMode == .off ? .secondary : Theme.accent)
                        }
                        .padding(.leading, 12)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.surface)
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("queueSheet")
    }
}

// MARK: - Equalizer

struct EqualizerView: View {
    @ObservedObject var eq: Equalizer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Toggle(isOn: $eq.enabled.animation(Motion.snappy)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Equalizer").font(.headline)
                            Text(eq.preset?.name ?? "Custom").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)
                    .padding(16)
                    .glassCard()

                    EQCurve(gains: eq.gains.map(Double.init), range: Double(Equalizer.range.upperBound))
                        .frame(height: 90)
                        .opacity(eq.enabled ? 1 : 0.3)
                        .animation(Motion.smooth, value: eq.gains)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(EQPreset.allCases) { preset in
                                let selected = eq.preset == preset
                                Button {
                                    Haptics.selection()
                                    withAnimation(Motion.smooth) { eq.select(preset) }
                                } label: {
                                    Text(preset.name)
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 9)
                                        .background {
                                            Capsule().fill(selected ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.08)))
                                        }
                                        .foregroundStyle(selected ? Color.white : Color.primary)
                                }
                                .buttonStyle(PressableStyle())
                                .accessibilityIdentifier("preset-\(preset.rawValue)")
                            }
                        }
                        .padding(.horizontal, 2)
                    }

                    HStack(alignment: .bottom, spacing: 0) {
                        VStack {
                            Text("+12")
                            Spacer()
                            Text("0")
                            Spacer()
                            Text("-12")
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(height: 230)
                        .padding(.bottom, 44)

                        ForEach(0..<Equalizer.frequencies.count, id: \.self) { band in
                            VStack(spacing: 8) {
                                VerticalSlider(value: Binding(
                                    get: { eq.gains[band] },
                                    set: { eq.setGain($0, band: band) }
                                ), range: Equalizer.range)
                                .frame(height: 230)
                                Text(String(format: "%+.0f", eq.gains[band]))
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(eq.gains[band] == 0 ? Color.secondary : Theme.accent)
                                Text(eq.label(for: band))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.vertical, 16)
                    .padding(.horizontal, 8)
                    .glassCard()
                    .opacity(eq.enabled ? 1 : 0.4)
                    .disabled(!eq.enabled)

                    Button {
                        Haptics.tap()
                        withAnimation(Motion.smooth) { eq.select(.flat) }
                    } label: {
                        Label("Reset to Flat", systemImage: "arrow.counterclockwise")
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(PressableStyle())
                }
                .padding(20)
            }
            .background(Theme.surface.ignoresSafeArea())
            .navigationTitle("Equalizer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("eqSheet")
    }
}

/// Smooth response curve through the band gains.
struct EQCurve: View {
    let gains: [Double]
    let range: Double

    var body: some View {
        GeometryReader { geo in
            let points = gains.enumerated().map { i, g -> CGPoint in
                let x = geo.size.width * CGFloat(i) / CGFloat(max(1, gains.count - 1))
                let y = geo.size.height * CGFloat(0.5 - g / (range * 2))
                return CGPoint(x: x, y: y)
            }
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
                }
                .stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                smoothPath(points, closeTo: geo.size.height)
                    .fill(LinearGradient(colors: [Theme.accent.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                smoothPath(points, closeTo: nil)
                    .stroke(Theme.accentGradient, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .shadow(color: Theme.accent.opacity(0.6), radius: 8)
            }
        }
    }

    private func smoothPath(_ pts: [CGPoint], closeTo bottom: CGFloat?) -> Path {
        Path { p in
            guard let first = pts.first else { return }
            p.move(to: first)
            for i in 1..<pts.count {
                let prev = pts[i - 1], cur = pts[i]
                let mid = (cur.x - prev.x) / 2
                p.addCurve(to: cur, control1: CGPoint(x: prev.x + mid, y: prev.y), control2: CGPoint(x: cur.x - mid, y: cur.y))
            }
            if let bottom, let last = pts.last {
                p.addLine(to: CGPoint(x: last.x, y: bottom))
                p.addLine(to: CGPoint(x: first.x, y: bottom))
                p.closeSubpath()
            }
        }
    }
}

struct VerticalSlider: View {
    @Binding var value: Float
    let range: ClosedRange<Float>
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let span = range.upperBound - range.lowerBound
            let fraction = CGFloat((value - range.lowerBound) / span)
            let zeroY = h * (1 - CGFloat((0 - range.lowerBound) / span))
            let knobY = h * (1 - fraction)
            ZStack(alignment: .top) {
                Capsule().fill(Color.white.opacity(0.12)).frame(width: 5)
                Capsule()
                    .fill(Theme.accentGradient)
                    .frame(width: 5, height: abs(knobY - zeroY))
                    .offset(y: min(knobY, zeroY))
                Circle()
                    .fill(.white)
                    .frame(width: 24, height: 24)
                    .shadow(color: Theme.accent.opacity(dragging ? 0.8 : 0.3), radius: dragging ? 10 : 4)
                    .scaleEffect(dragging ? 1.2 : 1)
                    .offset(y: knobY - 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    if !dragging { Haptics.soft() }
                    dragging = true
                    let f = 1 - max(0, min(1, g.location.y / h))
                    let raw = range.lowerBound + Float(f) * span
                    let stepped = (raw * 2).rounded() / 2 // 0.5 dB steps
                    if stepped == 0 && value != 0 { Haptics.selection() }
                    value = stepped
                }
                .onEnded { _ in dragging = false })
            .animation(Motion.snappy, value: dragging)
        }
    }
}
