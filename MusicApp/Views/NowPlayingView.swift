import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var showEQ = false
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        ZStack {
            background
            if let track = player.current {
                VStack(spacing: 0) {
                    topBar(track)
                    Group {
                        if showLyrics {
                            LyricsView(track: track, clock: player.clock)
                                .transition(.opacity)
                        } else {
                            artwork(track)
                                .transition(.opacity)
                        }
                    }
                    .frame(maxHeight: .infinity)

                    titleRow(track)
                        .padding(.horizontal, 28)
                    Scrubber(clock: player.clock) { player.seek(to: $0) }
                        .padding(.horizontal, 28)
                        .padding(.top, 14)
                    transport
                        .padding(.top, 8)
                    bottomBar(track)
                        .padding(.horizontal, 36)
                        .padding(.top, 14)
                        .padding(.bottom, 8)
                }
            } else {
                Text("Nothing playing").foregroundStyle(.secondary)
            }
        }
        .offset(y: dragOffset)
        .gesture(
            DragGesture()
                .onChanged { v in dragOffset = max(0, v.translation.height) }
                .onEnded { v in
                    if v.translation.height > 140 || v.predictedEndTranslation.height > 400 {
                        dismiss()
                    } else {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { dragOffset = 0 }
                    }
                }
        )
        .sheet(isPresented: $showQueue) { QueueView().presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showEQ) { EqualizerView(eq: player.equalizer).presentationDetents([.medium, .large]) }
        .animation(.easeInOut(duration: 0.25), value: showLyrics)
    }

    // MARK: Pieces

    private var background: some View {
        ZStack {
            Theme.background
            if let track = player.current {
                ArtworkView(track: track, large: true, cornerRadius: 0)
                    .scaleEffect(1.6)
                    .blur(radius: 70)
                    .opacity(0.55)
                    .id(track.id)
                    .transition(.opacity)
            }
            LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.5), value: player.current?.id)
    }

    private func topBar(_ track: Track) -> some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            Spacer()
            VStack(spacing: 1) {
                Text("PLAYING FROM").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(track.album.isEmpty ? track.artist : track.album).font(.footnote.weight(.semibold)).lineLimit(1)
            }
            Spacer()
            TrackMenu(track: track) {
                Image(systemName: "ellipsis").font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
    }

    private func artwork(_ track: Track) -> some View {
        GeometryReader { geo in
            let side = min(geo.size.width - 56, geo.size.height - 20)
            ArtworkView(track: track, large: true, cornerRadius: 14)
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.55), radius: 30, y: 16)
                .scaleEffect(player.isPlaying ? 1 : 0.86)
                .animation(.spring(response: 0.45, dampingFraction: 0.75), value: player.isPlaying)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if player.isLoading {
                        ProgressView().controlSize(.large).tint(.white)
                    }
                }
        }
    }

    private func titleRow(_ track: Track) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(track.title).font(.title2.bold()).lineLimit(1)
                Text(track.artist).font(.title3).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button { library.toggleLike(track) } label: {
                Image(systemName: library.isLiked(track) ? "heart.fill" : "heart")
                    .font(.title2)
                    .foregroundStyle(library.isLiked(track) ? Theme.accent : .primary)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            DownloadButton(track: track, size: 28)
        }
    }

    private var transport: some View {
        HStack {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle").font(.title3)
                    .foregroundStyle(player.shuffle ? Theme.accent : .secondary)
            }
            Spacer()
            Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 30)) }
            Spacer()
            Button { player.togglePlayPause() } label: {
                ZStack {
                    Circle().fill(.white).frame(width: 74, height: 74)
                    if player.isLoading {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(.black)
                            .offset(x: player.isPlaying ? 0 : 2)
                    }
                }
            }
            Spacer()
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 30)) }
            Spacer()
            Button { player.cycleRepeat() } label: {
                Image(systemName: player.repeatMode.symbol).font(.title3)
                    .foregroundStyle(player.repeatMode == .off ? .secondary : Theme.accent)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .padding(.horizontal, 30)
    }

    private func bottomBar(_ track: Track) -> some View {
        HStack {
            Button { showLyrics.toggle() } label: {
                Image(systemName: "quote.bubble\(showLyrics ? ".fill" : "")")
                    .foregroundStyle(showLyrics ? Theme.accent : .secondary)
            }
            Spacer()
            Button { showEQ = true } label: {
                Image(systemName: "slider.vertical.3")
                    .foregroundStyle(player.equalizer.enabled ? Theme.accent : .secondary)
            }
            Spacer()
            Button { showQueue = true } label: {
                Image(systemName: "list.bullet").foregroundStyle(.secondary)
            }
        }
        .font(.title3)
        .buttonStyle(.plain)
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
        VStack(spacing: 6) {
            GeometryReader { geo in
                let width = geo.size.width
                let fraction = clock.duration > 0 ? min(1, max(0, shown / clock.duration)) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2))
                    Capsule().fill(Color.white).frame(width: width * fraction)
                }
                .frame(height: dragging ? 9 : 5)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            dragging = true
                            dragValue = max(0, min(1, v.location.x / width)) * clock.duration
                        }
                        .onEnded { _ in
                            onSeek(dragValue)
                            dragging = false
                        }
                )
                .animation(.easeOut(duration: 0.15), value: dragging)
            }
            .frame(height: 22)

            HStack {
                Text(shown.mmss)
                Spacer()
                Text("-" + max(0, clock.duration - shown).mmss)
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Lyrics

struct LyricsView: View {
    let track: Track
    @ObservedObject var clock: PlaybackClock
    @EnvironmentObject private var player: PlayerController

    @State private var lyrics: Lyrics?
    @State private var loading = true

    private var activeIndex: Int? {
        guard let lines = lyrics?.synced, !lines.isEmpty else { return nil }
        let t = clock.currentTime + 0.25
        return lines.lastIndex { $0.time <= t }
    }

    var body: some View {
        Group {
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lyrics, !lyrics.synced.isEmpty {
                synced(lyrics.synced)
            } else if let plain = lyrics?.plain, !plain.isEmpty {
                ScrollView(showsIndicators: false) {
                    Text(plain)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(28)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: lyrics?.instrumental == true ? "pianokeys" : "text.quote").font(.largeTitle)
                    Text(lyrics?.instrumental == true ? "Instrumental" : "No lyrics available")
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: track.id) {
            loading = true
            lyrics = await LyricsService.shared.lyrics(for: track)
            loading = false
        }
    }

    private func synced(_ lines: [LyricLine]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    Color.clear.frame(height: 120)
                    ForEach(lines) { line in
                        let active = line.id == activeIndex
                        let past = (activeIndex ?? -1) > line.id
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.white.opacity(active ? 1 : (past ? 0.35 : 0.45)))
                            .scaleEffect(active ? 1 : 0.96, anchor: .leading)
                            .blur(radius: active ? 0 : 0.6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(line.id)
                            .onTapGesture { player.seek(to: line.time) }
                            .animation(.easeOut(duration: 0.3), value: active)
                    }
                    Color.clear.frame(height: 220)
                }
                .padding(.horizontal, 28)
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                         .init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .onChange(of: activeIndex) { idx in
                guard let idx else { return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.9)) {
                    proxy.scrollTo(idx, anchor: UnitPoint(x: 0.5, y: 0.35))
                }
            }
            .onAppear {
                if let idx = activeIndex { proxy.scrollTo(idx, anchor: UnitPoint(x: 0.5, y: 0.35)) }
            }
        }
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
                    Section("Now Playing") {
                        HStack(spacing: 12) {
                            ArtworkView(track: current, cornerRadius: 6).frame(width: 44, height: 44)
                            VStack(alignment: .leading) {
                                Text(current.title).font(.body.weight(.semibold)).foregroundStyle(Theme.accent).lineLimit(1)
                                Text(current.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
                Section(player.upNext.isEmpty ? "Up Next — empty" : "Up Next") {
                    ForEach(Array(player.upNext.enumerated()), id: \.offset) { offset, track in
                        HStack(spacing: 12) {
                            ArtworkView(track: track, cornerRadius: 6).frame(width: 44, height: 44)
                            VStack(alignment: .leading) {
                                Text(track.title).lineLimit(1)
                                Text(track.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if LocalStore.isDownloaded(track.id) {
                                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent).font(.footnote)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { player.jump(toUpNext: offset) }
                    }
                    .onDelete { player.removeUpNext(at: $0) }
                    .onMove { player.moveUpNext(from: $0, to: $1) }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .navigationBarLeading) {
                    HStack {
                        Button { player.toggleShuffle() } label: {
                            Image(systemName: "shuffle").foregroundStyle(player.shuffle ? Theme.accent : .secondary)
                        }
                        Button { player.cycleRepeat() } label: {
                            Image(systemName: player.repeatMode.symbol)
                                .foregroundStyle(player.repeatMode == .off ? .secondary : Theme.accent)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Equalizer

struct EqualizerView: View {
    @ObservedObject var eq: Equalizer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Toggle("Equalizer", isOn: $eq.enabled)
                    .font(.headline)
                    .tint(Theme.accent)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(EQPreset.allCases) { preset in
                            Button { eq.select(preset) } label: {
                                Text(preset.name)
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(eq.preset == preset ? Theme.accent : Theme.card, in: Capsule())
                                    .foregroundStyle(eq.preset == preset ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                        Text("Custom")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(eq.preset == nil ? Theme.accent.opacity(0.35) : Theme.card.opacity(0.5), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .bottom, spacing: 0) {
                    VStack {
                        Text("+12").font(.caption2)
                        Spacer()
                        Text("0").font(.caption2)
                        Spacer()
                        Text("-12").font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                    .frame(height: 220)
                    .padding(.bottom, 26)

                    ForEach(0..<Equalizer.frequencies.count, id: \.self) { band in
                        VStack(spacing: 8) {
                            VerticalSlider(value: Binding(
                                get: { eq.gains[band] },
                                set: { eq.setGain($0, band: band) }
                            ), range: Equalizer.range)
                            .frame(height: 220)
                            Text(eq.label(for: band)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .opacity(eq.enabled ? 1 : 0.4)
                .disabled(!eq.enabled)

                Button("Reset to Flat") { eq.select(.flat) }
                    .font(.subheadline)
                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle("Equalizer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

struct VerticalSlider: View {
    @Binding var value: Float
    let range: ClosedRange<Float>

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let span = range.upperBound - range.lowerBound
            let fraction = CGFloat((value - range.lowerBound) / span)
            let zeroY = h * (1 - CGFloat((0 - range.lowerBound) / span))
            let knobY = h * (1 - fraction)
            ZStack(alignment: .top) {
                Capsule().fill(Color.white.opacity(0.15)).frame(width: 4)
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: 4, height: abs(knobY - zeroY))
                    .offset(y: min(knobY, zeroY))
                Circle()
                    .fill(.white)
                    .frame(width: 22, height: 22)
                    .shadow(radius: 3)
                    .offset(y: knobY - 11)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let f = 1 - max(0, min(1, g.location.y / h))
                let raw = range.lowerBound + Float(f) * span
                value = (raw * 2).rounded() / 2 // 0.5 dB steps
            })
        }
    }
}
