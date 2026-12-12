import SwiftUI

// MARK: - Progress ring / download button

struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat = 2.5

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.03, progress))
                .stroke(Theme.accentGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.25), value: progress)
        }
    }
}

struct SpinningRing: View {
    var lineWidth: CGFloat = 2.5
    @State private var spin = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.7)
            .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(spin ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: spin)
            .onAppear { spin = true }
    }
}

/// Download control with progress ring. Tap to download, tap again to cancel / remove.
struct DownloadButton: View {
    let track: Track
    var size: CGFloat = 22
    @EnvironmentObject private var downloads: DownloadManager
    @State private var confirmDelete = false

    var body: some View {
        Button {
            switch downloads.state(for: track) {
            case .downloaded: confirmDelete = true
            case let s where s.isActive: Haptics.soft(); downloads.cancel(track)
            default: Haptics.tap(); downloads.download(track)
            }
        } label: {
            DownloadStateIcon(state: downloads.state(for: track), size: size)
                .frame(width: size + 12, height: size + 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.85))
        .accessibilityLabel("Download")
        .confirmationDialog("Remove download?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Remove from Downloads", role: .destructive) { downloads.delete(track) }
        } message: {
            Text("\(track.title) will no longer be available offline.")
        }
    }
}

struct DownloadStateIcon: View {
    let state: DownloadManager.State
    var size: CGFloat = 22
    @State private var pop = false

    var body: some View {
        ZStack {
            switch state {
            case .idle:
                Image(systemName: "arrow.down.circle").resizable().foregroundStyle(.secondary)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            case .failed:
                Image(systemName: "exclamationmark.arrow.circlepath").resizable().foregroundStyle(.orange)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            case .queued, .resolving, .finishing:
                SpinningRing().transition(.opacity)
            case .downloading(let p):
                ProgressRing(progress: p)
                RoundedRectangle(cornerRadius: 1.5).fill(Theme.accent).frame(width: size * 0.3, height: size * 0.3)
            case .downloaded:
                Image(systemName: "arrow.down.circle.fill").resizable()
                    .foregroundStyle(Theme.accentGradient)
                    .scaleEffect(pop ? 1.25 : 1)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .animation(Motion.bouncy, value: state)
        .onChange(of: state) { newValue in
            guard newValue == .downloaded else { return }
            Haptics.success()
            withAnimation(Motion.bouncy) { pop = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { withAnimation(Motion.bouncy) { pop = false } }
        }
    }
}

// MARK: - Heart

struct HeartButton: View {
    let track: Track
    var size: CGFloat = 22
    @EnvironmentObject private var library: LibraryStore
    @State private var burst = false

    var body: some View {
        let liked = library.isLiked(track)
        Button {
            Haptics.medium()
            withAnimation(Motion.bouncy) { library.toggleLike(track) }
            if !liked {
                burst = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { burst = false }
            }
        } label: {
            ZStack {
                Circle()
                    .stroke(Theme.love.opacity(burst ? 0 : 0.6), lineWidth: burst ? 1 : 6)
                    .scaleEffect(burst ? 1.8 : 0.4)
                    .opacity(burst ? 1 : 0)
                    .animation(burst ? .easeOut(duration: 0.4) : nil, value: burst)
                Image(systemName: liked ? "heart.fill" : "heart")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(liked ? AnyShapeStyle(Theme.love) : AnyShapeStyle(Color.primary.opacity(0.85)))
                    .scaleEffect(burst ? 1.25 : 1)
                    .animation(Motion.bouncy, value: burst)
                    .symbolMorph()
            }
            .frame(width: size + 20, height: size + 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.85))
        .accessibilityLabel(liked ? "Unlike" : "Like")
    }
}

// MARK: - Track row

struct TrackRow: View {
    let track: Track
    var number: Int?
    var showArtwork = true
    var showDuration = false
    var index = 0
    var action: () -> Void

    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var network: NetworkMonitor
    @State private var flash = false

    private var isCurrent: Bool { player.current?.id == track.id }
    private var unavailable: Bool { !network.isOnlinePublished && downloads.state(for: track) != .downloaded }

    var body: some View {
        HStack(spacing: 12) {
            if let number, !showArtwork {
                ZStack {
                    if isCurrent {
                        NowPlayingBars(animating: player.isPlaying).frame(width: 14, height: 12)
                    } else {
                        Text("\(number)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 26)
            }
            if showArtwork {
                ArtworkView(track: track, cornerRadius: 8)
                    .frame(width: 50, height: 50)
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.black.opacity(0.45))
                            NowPlayingBars(animating: player.isPlaying).frame(width: 16, height: 14)
                        }
                    }
                    .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.body.weight(isCurrent ? .semibold : .medium))
                    .foregroundStyle(isCurrent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if track.explicit {
                        Image(systemName: "e.square.fill").font(.caption2).foregroundStyle(.secondary)
                    }
                    if downloads.state(for: track) == .downloaded {
                        Image(systemName: "arrow.down.circle.fill").font(.caption2).foregroundStyle(Theme.accent)
                    }
                    Text(track.artist).lineLimit(1)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            if showDuration && track.duration > 0 {
                Text(track.duration.mmss).font(.footnote.monospacedDigit()).foregroundStyle(.tertiary)
            }
            DownloadButton(track: track, size: 20)
            TrackMenu(track: track) {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 40)
                    .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(flash ? 0.08 : 0))
                .padding(.horizontal, -8)
        )
        .opacity(unavailable ? 0.38 : 1)
        .contentShape(Rectangle())
        .onTapGesture {
            Haptics.selection()
            withAnimation(.easeOut(duration: 0.08)) { flash = true }
            withAnimation(.easeOut(duration: 0.35).delay(0.1)) { flash = false }
            action()
        }
        .contextMenu { TrackMenuItems(track: track) }
        .animation(Motion.snappy, value: isCurrent)
        .appearAnimation(index: index)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trackRow")
    }
}

struct TrackMenu<Label: View>: View {
    let track: Track
    @ViewBuilder var label: () -> Label

    var body: some View {
        Menu { TrackMenuItems(track: track) } label: { label() }
    }
}

struct TrackMenuItems: View {
    let track: Track
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var ui: UIState

    var body: some View {
        Button {
            player.playNext(track)
            ui.show("Playing next", symbol: "text.insert")
        } label: { Label("Play Next", systemImage: "text.insert") }
        Button {
            player.addToQueue(track)
            ui.show("Added to queue", symbol: "text.append")
        } label: { Label("Add to Queue", systemImage: "text.append") }
        Button { ui.playlistSheet = TrackBatch(tracks: [track]) } label: {
            Label("Add to Playlist…", systemImage: "music.note.list")
        }
        Button {
            let wasLiked = library.isLiked(track)
            library.toggleLike(track)
            ui.show(wasLiked ? "Removed from Liked Songs" : "Added to Liked Songs", symbol: wasLiked ? "heart.slash" : "heart.fill")
        } label: {
            library.isLiked(track)
                ? Label("Unlike", systemImage: "heart.slash")
                : Label("Like", systemImage: "heart")
        }
        Divider()
        switch downloads.state(for: track) {
        case .downloaded:
            Button(role: .destructive) { downloads.delete(track) } label: { Label("Remove Download", systemImage: "trash") }
        case let s where s.isActive:
            Button { downloads.cancel(track) } label: { Label("Cancel Download", systemImage: "xmark.circle") }
        default:
            Button {
                downloads.download(track)
                ui.show("Downloading", symbol: "arrow.down.circle.fill")
            } label: { Label("Download", systemImage: "arrow.down.circle") }
        }
    }
}

/// Animated equalizer bars shown on the playing row. Driven by a TimelineView (paused when the
/// music is paused or Reduce Motion is on), so they never get stuck mid-animation.
struct NowPlayingBars: View {
    var animating: Bool
    var tint: Color = Theme.accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let speeds: [Double] = [7.3, 9.1, 6.1]
    private static let phases: [Double] = [0, 1.9, 3.7]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animating || reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule()
                        .fill(tint)
                        .frame(width: 3)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .scaleEffect(x: 1, y: level(i, t), anchor: .bottom)
                }
            }
        }
        .animation(.easeOut(duration: 0.25), value: animating)
        .accessibilityHidden(true)
    }

    private func level(_ i: Int, _ t: Double) -> CGFloat {
        guard animating else { return 0.28 }
        guard !reduceMotion else { return [0.55, 0.9, 0.7][i] }
        let v = sin(t * Self.speeds[i] + Self.phases[i]) * 0.6 + sin(t * Self.speeds[i] * 0.47 + Self.phases[i] * 2) * 0.4
        return 0.28 + 0.72 * CGFloat((v + 1) / 2)
    }
}

// MARK: - Collection header (album / playlist)

struct CollectionActions: View {
    let tracks: [Track]
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var ui: UIState

    private var allDownloaded: Bool { !tracks.isEmpty && tracks.allSatisfy { downloads.state(for: $0) == .downloaded } }
    private var downloadingCount: Int { tracks.filter { downloads.state(for: $0).isActive }.count }
    private var downloadedCount: Int { tracks.filter { downloads.state(for: $0) == .downloaded }.count }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                Haptics.medium()
                player.play(tracks)
            } label: {
                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(filled: true))
            .accessibilityIdentifier("playAll")

            Button {
                Haptics.medium()
                player.play(tracks, shuffled: true)
            } label: {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(filled: false))

            Button {
                Haptics.tap()
                let remaining = tracks.count - downloadedCount
                downloads.download(tracks)
                ui.show("Downloading \(remaining) song\(remaining == 1 ? "" : "s")", symbol: "arrow.down.circle.fill")
            } label: {
                ZStack {
                    if allDownloaded {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accentGradient)
                            .transition(.scale.combined(with: .opacity))
                    } else if downloadingCount > 0 {
                        ProgressRing(progress: tracks.isEmpty ? 0 : Double(downloadedCount) / Double(tracks.count), lineWidth: 3)
                            .frame(width: 22, height: 22)
                            .transition(.opacity)
                    } else {
                        Image(systemName: "arrow.down").transition(.scale.combined(with: .opacity))
                    }
                }
                .font(.title3.weight(.semibold))
                .frame(width: 50, height: 50)
                .background(Color.white.opacity(0.09), in: Circle())
                .overlay(Circle().stroke(Theme.stroke))
                .animation(Motion.bouncy, value: allDownloaded)
                .animation(Motion.snappy, value: downloadingCount > 0)
            }
            .buttonStyle(PressableStyle())
            .disabled(allDownloaded || tracks.isEmpty)
            .accessibilityLabel("Download all")
        }
        .disabled(tracks.isEmpty)
        .opacity(tracks.isEmpty ? 0.5 : 1)
    }
}

// MARK: - Misc

struct OfflineBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
            Text("Offline — playing your downloads")
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.vertical, 9)
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 12)
        .frame(maxWidth: .infinity)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.accentGradient)
                .frame(width: 84, height: 84)
                .background(Circle().fill(Color.white.opacity(0.06)))
            Text(title).font(.title3.bold())
            if !message.isEmpty {
                Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .padding(36)
        .frame(maxWidth: .infinity)
        .appearAnimation()
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String?
    init(_ title: String, subtitle: String? = nil) { self.title = title; self.subtitle = subtitle }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(.primary)
            if let subtitle {
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .textCase(nil)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 10)
    }
}

/// Square card used in horizontal shelves and grids.
struct CoverCard: View {
    @EnvironmentObject private var player: PlayerController
    let title: String
    let subtitle: String
    let url: URL?
    var circular = false
    var width: CGFloat = 150
    /// When the card shows a song, its cover loads local-first (works offline).
    var track: Track?

    var body: some View {
        VStack(alignment: circular ? .center : .leading, spacing: 7) {
            Group {
                if let track {
                    ArtworkView(track: track, cornerRadius: 12)
                } else {
                    ArtworkView(url: url, cornerRadius: circular ? width / 2 : 12, symbol: circular ? "person.fill" : "square.stack")
                }
            }
            .frame(width: width, height: width)
            .overlay(alignment: .bottomTrailing) {
                if let track, player.current?.id == track.id {
                    NowPlayingBars(animating: player.isPlaying, tint: .white)
                        .frame(width: 14, height: 12)
                        .padding(8)
                        .background(.ultraThinMaterial, in: Circle())
                        .padding(8)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .animation(Motion.snappy, value: player.current?.id == track?.id)
            .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
            VStack(alignment: circular ? .center : .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(width: width)
    }
}

/// Loading placeholder row.
struct SkeletonRow: View {
    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)).frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(Color.white.opacity(0.08)).frame(width: 170, height: 11)
                Capsule().fill(Color.white.opacity(0.06)).frame(width: 110, height: 9)
            }
            Spacer()
        }
        .shimmer()
        .accessibilityHidden(true)
    }
}

/// Floating confirmation / error capsule.
struct ToastView: View {
    let toast: UIState.Toast

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.symbol)
                .foregroundStyle(toast.isError ? AnyShapeStyle(Color.orange) : AnyShapeStyle(Theme.accentGradient))
            Text(toast.message).font(.subheadline.weight(.semibold)).lineLimit(2)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Theme.stroke))
        .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
        .padding(.horizontal, 24)
        .accessibilityIdentifier("toast")
    }
}
