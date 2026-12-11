import SwiftUI

struct RootView: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var ui: UIState
    @EnvironmentObject private var network: NetworkMonitor

    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { SearchView() }
                .safeAreaInset(edge: .bottom) { MiniPlayerBar() }
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(0)

            NavigationStack { LibraryView() }
                .safeAreaInset(edge: .bottom) { MiniPlayerBar() }
                .tabItem { Label("Library", systemImage: "square.stack.fill") }
                .tag(1)
        }
        .onAppear { if !network.isOnlinePublished { tab = 1 } }
        .fullScreenCover(isPresented: $ui.showPlayer) {
            NowPlayingView()
        }
        .sheet(item: $ui.playlistSheet) { batch in
            AddToPlaylistSheet(tracks: batch.tracks)
                .presentationDetents([.medium, .large])
        }
        .overlay(alignment: .top) {
            if let message = player.errorMessage {
                ErrorToast(message: message) { player.errorMessage = nil }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: player.errorMessage)
    }
}

struct TrackBatch: Identifiable {
    let id = UUID()
    let tracks: [Track]
}

struct ErrorToast: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).font(.footnote).lineLimit(3)
            Spacer(minLength: 0)
            Button(action: dismiss) { Image(systemName: "xmark").font(.footnote.bold()) }
                .buttonStyle(.plain)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal)
        .padding(.top, 4)
        .task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            dismiss()
        }
    }
}

// MARK: - Mini player

struct MiniPlayerBar: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var ui: UIState

    var body: some View {
        if let track = player.current {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ArtworkView(track: track, cornerRadius: 6)
                        .frame(width: 44, height: 44)
                        .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if player.isLoading {
                        ProgressView().frame(width: 36, height: 36)
                    } else {
                        Button { player.togglePlayPause() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title2)
                                .frame(width: 36, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Button { player.next() } label: {
                        Image(systemName: "forward.fill")
                            .font(.title3)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                MiniProgress(clock: player.clock)
            }
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.06)))
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
            .onTapGesture { ui.showPlayer = true }
            .gesture(DragGesture(minimumDistance: 20).onEnded { v in
                if v.translation.height < -30 { ui.showPlayer = true }
                else if v.translation.width < -60 { player.next() }
                else if v.translation.width > 60 { player.previous() }
            })
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

private struct MiniProgress: View {
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(Theme.accent)
                .frame(width: geo.size.width * clock.progress, height: 2)
        }
        .frame(height: 2)
        .padding(.horizontal, 14)
        .padding(.bottom, 1)
    }
}
