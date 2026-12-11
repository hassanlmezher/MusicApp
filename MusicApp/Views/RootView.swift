import SwiftUI

struct RootView: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var ui: UIState
    @EnvironmentObject private var network: NetworkMonitor

    @State private var tab = 0

    var body: some View {
        ZStack {
            TabView(selection: $tab) {
                NavigationStack { SearchView() }
                    .safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayerBar() }
                    .tabItem { Label("Browse", systemImage: "square.grid.2x2.fill") }
                    .tag(0)

                NavigationStack { LibraryView() }
                    .safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayerBar() }
                    .tabItem { Label("Library", systemImage: "music.note.house.fill") }
                    .tag(1)
            }
            .onChange(of: tab) { _ in Haptics.selection() }

            if ui.showPlayer {
                NowPlayingView()
                    .transition(.move(edge: .bottom))
                    .zIndex(2)
            }
        }
        .animation(Motion.sheet, value: ui.showPlayer)
        .onAppear {
            if !network.isOnlinePublished { tab = 1 }
            configureAppearance()
        }
        .sheet(item: $ui.playlistSheet) { batch in
            AddToPlaylistSheet(tracks: batch.tracks)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .overlay(alignment: .top) {
            if let toast = ui.toast {
                ToastView(toast: toast)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9)))
                    .onTapGesture { ui.toast = nil }
                    .task(id: toast.id) {
                        try? await Task.sleep(nanoseconds: toast.isError ? 4_000_000_000 : 2_200_000_000)
                        if ui.toast?.id == toast.id { ui.toast = nil }
                    }
                    .zIndex(3)
            }
        }
        .animation(Motion.bouncy, value: ui.toast)
        .onChange(of: player.errorMessage) { message in
            guard let message else { return }
            Haptics.warning()
            ui.toast = UIState.Toast(symbol: "exclamationmark.triangle.fill", message: message, isError: true)
            player.errorMessage = nil
        }
    }

    private func configureAppearance() {
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithDefaultBackground()
        tabAppearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance
    }
}

struct TrackBatch: Identifiable {
    let id = UUID()
    let tracks: [Track]
}

// MARK: - Mini player

struct MiniPlayerBar: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var ui: UIState
    @State private var dragX: CGFloat = 0
    @State private var dragY: CGFloat = 0

    var body: some View {
        ZStack {
            if let track = player.current {
                bar(track)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.smooth, value: player.current == nil)
    }

    private func bar(_ track: Track) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ArtworkView(track: track, cornerRadius: 8)
                    .frame(width: 46, height: 46)
                    .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
                    .id("art-\(track.id)")
                    .transition(slide)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .id("text-\(track.id)")
                .transition(slide)
                .frame(maxWidth: .infinity, alignment: .leading)

                ZStack {
                    if player.isLoading {
                        SpinningRing().frame(width: 22, height: 22).transition(.opacity)
                    } else {
                        Button {
                            Haptics.tap()
                            player.togglePlayPause()
                        } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title2)
                                .symbolMorph()
                                .frame(width: 40, height: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle(scale: 0.8))
                        .accessibilityIdentifier("miniPlayPause")
                        .transition(.opacity)
                    }
                }
                .frame(width: 40)
                .animation(Motion.snappy, value: player.isLoading)

                Button {
                    Haptics.tap()
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.title3)
                        .frame(width: 38, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.8))
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .padding(.vertical, 8)
            .clipped()
            .animation(Motion.smooth, value: track.id)

            MiniProgress(clock: player.clock)
        }
        .foregroundStyle(.primary)
        .glassCard(cornerRadius: 16)
        .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
        .offset(x: dragX, y: min(0, dragY) * 0.35)
        .contentShape(Rectangle())
        .onTapGesture {
            Haptics.soft()
            ui.showPlayer = true
        }
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { v in
                    if abs(v.translation.width) > abs(v.translation.height) {
                        dragX = rubberBand(v.translation.width, limit: 120)
                    } else {
                        dragY = v.translation.height
                    }
                }
                .onEnded { v in
                    let w = v.translation.width
                    if v.translation.height < -40 || v.predictedEndTranslation.height < -160 {
                        Haptics.soft()
                        ui.showPlayer = true
                    } else if w < -70 {
                        Haptics.tap()
                        player.next()
                    } else if w > 70 {
                        Haptics.tap()
                        player.previous()
                    }
                    withAnimation(Motion.bouncy) { dragX = 0; dragY = 0 }
                }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("miniPlayer")
    }

    private var slide: AnyTransition {
        let forward = player.transitionDirection >= 0
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    private func rubberBand(_ x: CGFloat, limit: CGFloat) -> CGFloat {
        let sign: CGFloat = x < 0 ? -1 : 1
        let a = abs(x)
        return sign * limit * (1 - 1 / (a / limit * 0.55 + 1))
    }
}

private struct MiniProgress: View {
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule()
                    .fill(Theme.accentGradient)
                    .frame(width: max(0, geo.size.width * clock.progress))
                    .animation(.linear(duration: 0.25), value: clock.progress)
            }
        }
        .frame(height: 2.5)
        .padding(.horizontal, 14)
        .padding(.bottom, 2)
    }
}
