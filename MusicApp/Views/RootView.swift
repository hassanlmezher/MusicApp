import SwiftUI

struct RootView: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var ui: UIState
    @EnvironmentObject private var network: NetworkMonitor

    @State private var tab: AppTab = .home

    var body: some View {
        ZStack {
            ZStack {
                tabRoot(.home) { HomeView(selectTab: { tab = $0 }) }
                tabRoot(.search) { SearchView() }
                tabRoot(.library) { LibraryView() }
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    MiniPlayerBar()
                    FloatingTabBar(selection: $tab)
                        .padding(.horizontal, 22)
                }
                .padding(.bottom, 2)
                .background(alignment: .bottom) {
                    LinearGradient(colors: [Theme.background.opacity(0), Theme.background.opacity(0.92)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 150)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
                .ignoresSafeArea(.keyboard, edges: .bottom)
            }

            if ui.showPlayer {
                NowPlayingView()
                    .transition(.move(edge: .bottom))
                    .zIndex(2)
            }
        }
        .animation(Motion.sheet, value: ui.showPlayer)
        .onAppear {
            if !network.isOnlinePublished { tab = .library }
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

    /// Each tab keeps its own navigation stack alive; only the selected one is visible.
    private func tabRoot<Content: View>(_ which: AppTab, @ViewBuilder content: () -> Content) -> some View {
        let selected = tab == which
        return NavigationStack { content() }
            .opacity(selected ? 1 : 0)
            .scaleEffect(selected ? 1 : 0.985)
            .allowsHitTesting(selected)
            .accessibilityHidden(!selected)
            .zIndex(selected ? 1 : 0)
            .animation(Motion.fade, value: selected)
    }

    private func configureAppearance() { Appearance.configure() }
}

/// Lets a screen scroll clear of the floating tab bar and mini player. It has to sit on the scroll
/// view itself: insets added around a NavigationStack don't reach the screens inside it.
private struct BottomBarInset: ViewModifier {
    @EnvironmentObject private var player: PlayerController

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: player.current == nil ? 74 : 142)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    func bottomBarInset() -> some View { modifier(BottomBarInset()) }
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
                    .transition(artSwap)
                // Only the text slides on skip, so it is clipped on its own.
                ZStack(alignment: .leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .id("text-\(track.id)")
                    .transition(slide)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()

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
            .animation(Motion.smooth, value: track.id)

            MiniProgress(clock: player.clock)
        }
        .foregroundStyle(.primary)
        .glassCard(cornerRadius: 16)
        .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
        .padding(.horizontal, 12)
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

    /// Cover crossfades with a small spring scale when the song changes.
    private var artSwap: AnyTransition {
        .asymmetric(insertion: .scale(scale: 0.7).combined(with: .opacity),
                    removal: .scale(scale: 1.15).combined(with: .opacity))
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
