import SwiftUI

struct HomeView: View {
    var selectTab: (AppTab) -> Void

    @StateObject private var feed = HomeFeed()
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var network: NetworkMonitor
    @EnvironmentObject private var downloads: DownloadManager

    private var historyKey: String {
        "\(library.recent.first?.id ?? "")|\(library.liked.count)|\(downloads.downloaded.count)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                GreetingHeader { selectTab(.search) }
                    .padding(.horizontal, 20)
                    .appearAnimation()

                if !network.isOnlinePublished {
                    OfflineBanner().padding(.horizontal, 20)
                }

                if player.current != nil {
                    NowPlayingCard()
                        .padding(.horizontal, 20)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                SpeedDial()
                    .padding(.horizontal, 20)
                    .appearAnimation(index: 1)

                DJCard(fallback: feed.fallbackTracks)
                    .padding(.horizontal, 20)
                    .appearAnimation(index: 2)

                if !library.recent.isEmpty {
                    Shelf(title: "Jump back in") {
                        ForEach(Array(library.recent.prefix(15).enumerated()), id: \.element.id) { index, track in
                            Button {
                                Haptics.selection()
                                player.play(Array(library.recent), startAt: index)
                            } label: {
                                CoverCard(title: track.title, subtitle: track.artist,
                                          url: track.artworkSmallURL ?? track.artworkURL, width: 140, track: track)
                            }
                            .buttonStyle(PressableStyle(scale: 0.96))
                        }
                    }
                }

                if feed.isPersonalized {
                    if !feed.suggested.isEmpty {
                        Shelf(title: "Suggested for You") {
                            ForEach(Array(feed.suggested.enumerated()), id: \.element.id) { index, track in
                                Button {
                                    Haptics.selection()
                                    player.play(feed.suggested, startAt: index)
                                } label: {
                                    CoverCard(title: track.title, subtitle: track.artist,
                                              url: track.artworkSmallURL ?? track.artworkURL, track: track)
                                }
                                .buttonStyle(PressableStyle(scale: 0.96))
                            }
                        }
                        .accessibilityIdentifier("suggestedForYou")
                    }

                    ForEach(feed.moreLike) { shelf in
                        Shelf(title: "More Like \(shelf.seed.name)") {
                            ForEach(Array(shelf.tracks.enumerated()), id: \.element.id) { index, track in
                                Button {
                                    Haptics.selection()
                                    player.play(shelf.tracks, startAt: index)
                                } label: {
                                    CoverCard(title: track.title, subtitle: track.artist,
                                              url: track.artworkSmallURL ?? track.artworkURL, width: 140, track: track)
                                }
                                .buttonStyle(PressableStyle(scale: 0.96))
                            }
                            ForEach(shelf.artists.prefix(8)) { artist in
                                NavigationLink { ArtistDetailView(artist: artist) } label: {
                                    CoverCard(title: artist.name, subtitle: "Artist",
                                              url: artist.pictureSmallURL ?? artist.pictureURL, circular: true, width: 120)
                                }
                                .buttonStyle(PressableStyle(scale: 0.96))
                            }
                        }
                    }
                } else if !feed.chartTracks.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Top 50 right now", subtitle: "Play a few songs and this becomes yours").padding(.horizontal)
                        TopSongsGrid(tracks: Array(feed.chartTracks.prefix(20)), startRank: 1) { index in
                            player.play(feed.chartTracks, startAt: index)
                        }
                    }
                }

                if feed.isEmpty {
                    if let error = feed.error {
                        EmptyStateView(symbol: "wifi.exclamationmark", title: "Can't reach Deezer", message: error)
                    } else {
                        VStack(spacing: 14) {
                            ForEach(0..<4, id: \.self) { _ in SkeletonRow() }
                        }
                        .padding(.horizontal, 20)
                    }
                }

                if !feed.isPersonalized && !feed.chartAlbums.isEmpty {
                    Shelf(title: "Albums everyone's playing") {
                        ForEach(feed.chartAlbums) { album in
                            NavigationLink { AlbumDetailView(album: album) } label: {
                                CoverCard(title: album.title, subtitle: album.artist, url: album.coverSmallURL ?? album.coverURL)
                            }
                            .buttonStyle(PressableStyle(scale: 0.96))
                        }
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
            .animation(Motion.smooth, value: player.current == nil)
        }
        .bottomBarInset()
        .background(HomeBackdrop().ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        // Reload when this phone's listening history changes (a play, a like, a download).
        .task(id: historyKey) { await feed.load() }
        .refreshable { await feed.load(force: true) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("homeScreen")
    }
}

// MARK: - Backdrop

/// Faint glow from the current song's artwork behind the top of Home.
private struct HomeBackdrop: View {
    @EnvironmentObject private var player: PlayerController
    @State private var palette: [Color] = []

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background
            LinearGradient(colors: [(palette.first ?? Theme.accent).opacity(0.45), (palette.dropFirst().first ?? Theme.accentSecondary).opacity(0.18), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 420)
                .blur(radius: 30)
                .animation(.easeInOut(duration: 1), value: palette)
        }
        .task(id: player.current?.id) {
            guard let track = player.current else { palette = []; return }
            palette = await ImageLoader.shared.palette(for: track)
        }
    }
}

// MARK: - Greeting

private struct GreetingHeader: View {
    let openSearch: () -> Void

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Up late"
        }
    }

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)).uppercased())
                    .font(.system(size: 12, weight: .bold))
                    .kerning(1.2)
                    .foregroundStyle(.secondary)
                Text(greeting)
                    .font(.display(42))
                    .foregroundStyle(.white)
            }
            Spacer()
            Button(action: {
                Haptics.tap()
                openSearch()
            }) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 42, height: 42)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.12)))
            }
            .buttonStyle(PressableStyle(scale: 0.88))
            .foregroundStyle(.white)
            .accessibilityLabel("Search")
            .padding(.bottom, 4)
        }
    }
}

// MARK: - Now playing card

private struct NowPlayingCard: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var ui: UIState

    var body: some View {
        if let track = player.current {
            Button {
                Haptics.soft()
                ui.showPlayer = true
            } label: {
                HStack(spacing: 14) {
                    ArtworkView(track: track, cornerRadius: 12)
                        .frame(width: 66, height: 66)
                        .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            NowPlayingBars(animating: player.isPlaying).frame(width: 12, height: 10)
                            Text(player.isPlaying ? "NOW PLAYING" : "PAUSED")
                                .font(.system(size: 10.5, weight: .heavy))
                                .kerning(1)
                                .foregroundStyle(Theme.accent)
                        }
                        Text(track.title).font(.display(21)).lineLimit(1)
                        Text(track.artist).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button {
                        Haptics.tap()
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.black)
                            .symbolMorph()
                            .frame(width: 48, height: 48)
                            .background(Circle().fill(.white))
                    }
                    .buttonStyle(PressableStyle(scale: 0.85))
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                }
                .padding(12)
                .foregroundStyle(.white)
                .background {
                    ZStack(alignment: .bottomLeading) {
                        RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.ultraThinMaterial)
                        CardProgress(clock: player.clock)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.1)))
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(PressableStyle(scale: 0.98))
            .accessibilityIdentifier("nowPlayingCard")
        }
    }
}

private struct CardProgress: View {
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        GeometryReader { geo in
            Rectangle()
                .fill(Theme.accentGradient)
                .frame(width: geo.size.width * clock.progress, height: 3)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .animation(.linear(duration: 0.25), value: clock.progress)
        }
    }
}

// MARK: - Speed dial

/// Six one-tap shortcuts: liked, downloads, playlists, then recent songs.
private struct SpeedDial: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var player: PlayerController

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    private enum Item: Identifiable {
        case liked, downloads, playlist(Playlist), track(Track, Int)
        var id: String {
            switch self {
            case .liked: return "liked"
            case .downloads: return "downloads"
            case .playlist(let p): return "p-\(p.id)"
            case .track(let t, _): return "t-\(t.id)"
            }
        }
    }

    private var items: [Item] {
        var out: [Item] = [.liked, .downloads]
        out += library.playlists.prefix(4).map { .playlist($0) }
        for (i, t) in library.recent.enumerated() where out.count < 6 { out.append(.track(t, i)) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Speed dial").font(.display(24))
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(items) { item in
                    tile(for: item)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("speedDial")
    }

    @ViewBuilder private func tile(for item: Item) -> some View {
        switch item {
        case .liked:
            NavigationLink { LikedSongsView() } label: {
                DialTile(title: "Liked Songs", subtitle: "\(library.liked.count) songs") {
                    GradientArt(symbol: "heart.fill", colors: [Theme.accent, Theme.accentSecondary])
                }
            }
            .buttonStyle(PressableStyle(scale: 0.96))
        case .downloads:
            NavigationLink { DownloadsView() } label: {
                DialTile(title: "Downloads", subtitle: "\(downloads.downloaded.count) offline") {
                    GradientArt(symbol: "arrow.down", colors: [Color(red: 0.07, green: 0.65, blue: 0.55), Color(red: 0.12, green: 0.4, blue: 0.86)])
                }
            }
            .buttonStyle(PressableStyle(scale: 0.96))
        case .playlist(let p):
            NavigationLink { PlaylistDetailView(playlistID: p.id) } label: {
                DialTile(title: p.name, subtitle: "\(p.tracks.count) songs") { PlaylistMosaic(tracks: p.tracks) }
            }
            .buttonStyle(PressableStyle(scale: 0.96))
        case .track(let t, let index):
            Button {
                Haptics.selection()
                player.play(Array(library.recent), startAt: index)
            } label: {
                DialTile(title: t.title, subtitle: t.artist) { ArtworkView(track: t, cornerRadius: 0) }
            }
            .buttonStyle(PressableStyle(scale: 0.96))
        }
    }
}

private struct DialTile<Art: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var art: () -> Art

    var body: some View {
        HStack(spacing: 10) {
            art()
                .frame(width: 54, height: 54)
                .clipped()
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 14, weight: .bold)).lineLimit(1)
                Text(subtitle).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .background(Color.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.06)))
    }
}

// MARK: - Your DJ

/// Builds a queue from the artists you play, or from a chosen vibe.
private struct DJCard: View {
    let fallback: [Track]

    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var ui: UIState
    @State private var vibe: Vibe = .forYou
    @State private var loading = false
    @State private var spin = false

    enum Vibe: String, CaseIterable, Identifiable {
        case forYou = "For you", chill = "Chill", gym = "Gym", drive = "Late night drive", focus = "Focus"
        var id: String { rawValue }
        var query: String {
            switch self {
            case .forYou: return ""
            case .chill: return "chill vibes"
            case .gym: return "workout hits"
            case .drive: return "late night drive"
            case .focus: return "lofi focus"
            }
        }
        var colors: [Color] {
            switch self {
            case .forYou: return [Theme.accent, Theme.accentSecondary]
            case .chill: return [Color(red: 0.1, green: 0.6, blue: 0.7), Color(red: 0.2, green: 0.35, blue: 0.8)]
            case .gym: return [Color(red: 0.95, green: 0.35, blue: 0.2), Color(red: 0.85, green: 0.15, blue: 0.4)]
            case .drive: return [Color(red: 0.35, green: 0.2, blue: 0.75), Color(red: 0.1, green: 0.1, blue: 0.35)]
            case .focus: return [Color(red: 0.25, green: 0.6, blue: 0.4), Color(red: 0.1, green: 0.35, blue: 0.4)]
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("YOUR DJ", systemImage: "waveform")
                        .font(.system(size: 11, weight: .heavy))
                        .kerning(1.2)
                        .foregroundStyle(.white.opacity(0.75))
                    Text(vibe == .forYou ? "Songs you love,\nand ones like them" : vibe.rawValue)
                        .font(.display(28))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .id(vibe)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                Spacer()
                Button(action: start) {
                    ZStack {
                        Circle().fill(.white).frame(width: 56, height: 56)
                        if loading {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: "play.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(.black).offset(x: 2)
                        }
                    }
                    .shadow(color: .black.opacity(0.3), radius: 10, y: 5)
                }
                .buttonStyle(PressableStyle(scale: 0.88))
                .disabled(loading)
                .accessibilityIdentifier("djPlay")
                .accessibilityLabel("Play Your DJ")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Vibe.allCases) { v in
                        ChipButton(symbol: nil, title: v.rawValue, active: v == vibe) {
                            withAnimation(Motion.smooth) { vibe = v }
                        }
                    }
                }
            }
        }
        .padding(18)
        .background {
            ZStack {
                LinearGradient(colors: vibe.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: 220, height: 220)
                    .offset(x: 130, y: spin ? -60 : -30)
                    .blur(radius: 10)
                Image(systemName: "waveform")
                    .font(.system(size: 150, weight: .black))
                    .foregroundStyle(.white.opacity(0.07))
                    .offset(x: 110, y: 20)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: (vibe.colors.first ?? .black).opacity(0.35), radius: 22, y: 10)
        .animation(.easeInOut(duration: 0.6), value: vibe)
        .onAppear {
            withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) { spin = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("djCard")
    }

    private func start() {
        Haptics.medium()
        loading = true
        Task {
            let tracks = await buildQueue()
            loading = false
            guard !tracks.isEmpty else {
                ui.show("Couldn't build a mix right now", symbol: "wifi.exclamationmark")
                return
            }
            player.play(tracks, startAt: 0)
            ui.show(vibe == .forYou ? "Your DJ is on" : "\(vibe.rawValue) mix is on", symbol: "waveform")
        }
    }

    private func buildQueue() async -> [Track] {
        if vibe != .forYou {
            let found = (try? await DeezerAPI.shared.searchTracks(vibe.query, limit: 40)) ?? []
            return Array(found.shuffled().prefix(30))
        }
        // Up to five artists this phone plays, likes or downloads most, a few top songs each.
        let artists = ListeningStats.shared
            .topArtists(5, liked: library.liked, downloaded: DownloadManager.shared.downloaded)
            .map(\.id)
        var mix: [Track] = []
        await withTaskGroup(of: [Track].self) { group in
            for id in artists {
                group.addTask { Array(((try? await DeezerAPI.shared.artistTopTracks(id, limit: 10)) ?? []).shuffled().prefix(6)) }
            }
            for await batch in group { mix += batch }
        }
        if mix.isEmpty { mix = fallback }
        var seen = Set<String>()
        return mix.shuffled().filter { seen.insert($0.id).inserted }.prefix(40).map { $0 }
    }
}
