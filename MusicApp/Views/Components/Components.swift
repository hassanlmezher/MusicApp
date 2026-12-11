import SwiftUI

// MARK: - Progress ring / download button

struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat = 2.5

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.02, progress))
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.2), value: progress)
        }
    }
}

struct SpinningRing: View {
    @State private var spin = false
    var body: some View {
        Circle()
            .trim(from: 0, to: 0.7)
            .stroke(Color.secondary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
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
            if downloads.state(for: track) == .downloaded {
                confirmDelete = true
            } else {
                downloads.toggle(track)
            }
        } label: {
            DownloadStateIcon(state: downloads.state(for: track), size: size)
        }
        .buttonStyle(.plain)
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

    var body: some View {
        ZStack {
            switch state {
            case .idle:
                Image(systemName: "arrow.down.circle").resizable().foregroundStyle(.secondary)
            case .failed:
                Image(systemName: "exclamationmark.arrow.circlepath").resizable().foregroundStyle(.orange)
            case .queued, .resolving, .finishing:
                SpinningRing()
            case .downloading(let p):
                ProgressRing(progress: p)
                RoundedRectangle(cornerRadius: 1.5).fill(Theme.accent).frame(width: size * 0.3, height: size * 0.3)
            case .downloaded:
                Image(systemName: "arrow.down.circle.fill").resizable().foregroundStyle(Theme.accent)
            }
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
    }
}

// MARK: - Track row

struct TrackRow: View {
    let track: Track
    var number: Int?
    var showArtwork = true
    var action: () -> Void

    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var network: NetworkMonitor

    private var isCurrent: Bool { player.current?.id == track.id }
    private var unavailable: Bool { !network.isOnlinePublished && downloads.state(for: track) != .downloaded }

    var body: some View {
        HStack(spacing: 12) {
            if let number, !showArtwork {
                Text("\(number)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
            }
            if showArtwork {
                ArtworkView(track: track, cornerRadius: 6)
                    .frame(width: 48, height: 48)
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.45))
                            NowPlayingBars(animating: player.isPlaying).frame(width: 16, height: 14)
                        }
                    }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? Theme.accent : .primary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if track.explicit {
                        Image(systemName: "e.square.fill").font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(track.artist).lineLimit(1)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            DownloadButton(track: track, size: 20)
            TrackMenu(track: track) {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 36)
                    .contentShape(Rectangle())
            }
        }
        .opacity(unavailable ? 0.4 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .contextMenu { TrackMenuItems(track: track) }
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
        Button { player.playNext(track) } label: { Label("Play Next", systemImage: "text.insert") }
        Button { player.addToQueue(track) } label: { Label("Add to Queue", systemImage: "text.append") }
        Button { ui.playlistSheet = TrackBatch(tracks: [track]) } label: { Label("Add to Playlist…", systemImage: "music.note.list") }
        Button { library.toggleLike(track) } label: {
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
            Button { downloads.download(track) } label: { Label("Download", systemImage: "arrow.down.circle") }
        }
    }
}

/// Animated equalizer bars shown on the playing row.
struct NowPlayingBars: View {
    var animating: Bool
    @State private var phase = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: 3)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .scaleEffect(x: 1, y: scale(for: i), anchor: .bottom)
            }
        }
        .animation(animating ? .easeInOut(duration: 0.45).repeatForever(autoreverses: true) : .default, value: phase)
        .onAppear { phase.toggle() }
        .onChange(of: animating) { _ in phase.toggle() }
    }

    private func scale(for index: Int) -> CGFloat {
        let high: [CGFloat] = [0.4, 1, 0.6]
        let low: [CGFloat] = [1, 0.35, 0.9]
        guard animating else { return 0.3 }
        return phase ? high[index] : low[index]
    }
}

// MARK: - Collection header (album / playlist)

struct CollectionActions: View {
    let tracks: [Track]
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var downloads: DownloadManager

    private var allDownloaded: Bool { !tracks.isEmpty && tracks.allSatisfy { downloads.state(for: $0) == .downloaded } }
    private var downloadingCount: Int { tracks.filter { downloads.state(for: $0).isActive }.count }

    var body: some View {
        HStack(spacing: 12) {
            Button { player.play(tracks) } label: {
                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(filled: true))
            Button { player.play(tracks, shuffled: true) } label: {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(filled: false))
            Button { downloads.download(tracks) } label: {
                Group {
                    if allDownloaded {
                        Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent)
                    } else if downloadingCount > 0 {
                        SpinningRing().frame(width: 20, height: 20)
                    } else {
                        Image(systemName: "arrow.down.circle")
                    }
                }
                .font(.title3)
                .frame(width: 46, height: 46)
                .background(Theme.card, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(allDownloaded || tracks.isEmpty)
            .accessibilityLabel("Download all")
        }
        .disabled(tracks.isEmpty)
    }
}

struct PillButtonStyle: ButtonStyle {
    var filled: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 13)
            .foregroundStyle(filled ? Color.white : Theme.accent)
            .background(filled ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Misc

struct OfflineBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
            Text("You're offline — playing downloads only")
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Theme.card)
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 44)).foregroundStyle(.secondary)
            Text(title).font(.title3.bold())
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(40)
        .frame(maxWidth: .infinity)
    }
}

/// Square card used in horizontal shelves and grids.
struct CoverCard: View {
    let title: String
    let subtitle: String
    let url: URL?
    var circular = false
    var width: CGFloat = 150

    var body: some View {
        VStack(alignment: circular ? .center : .leading, spacing: 6) {
            ArtworkView(url: url, cornerRadius: circular ? width / 2 : 10, symbol: circular ? "person.fill" : "square.stack")
                .frame(width: width, height: width)
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: width)
    }
}
