import SwiftUI

/// Header that stretches when pulled down and parallaxes on scroll (transform-only).
struct StretchyHeader<Content: View>: View {
    var height: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { geo in
            let minY = geo.frame(in: .global).minY
            let pull = max(0, minY)
            content()
                .frame(width: geo.size.width, height: height + pull)
                .clipped()
                .offset(y: minY > 0 ? -minY : -minY * 0.35)
        }
        .frame(height: height)
    }
}

// MARK: - Album

struct AlbumDetailView: View {
    let album: Album
    @State private var tracks: [Track] = []
    @State private var info: Album?
    @State private var error: String?
    @State private var palette: [Color] = []
    @EnvironmentObject private var player: PlayerController

    private var totalMinutes: Int { Int(tracks.reduce(0) { $0 + $1.duration } / 60) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                StretchyHeader(height: 260) {
                    ZStack {
                        LinearGradient(colors: [(palette.first ?? Theme.accent).opacity(0.85), Theme.background],
                                       startPoint: .top, endPoint: .bottom)
                        ArtworkView(url: album.coverURL ?? album.coverSmallURL, cornerRadius: 0, symbol: "square.stack")
                            .blur(radius: 50)
                            .opacity(0.45)
                    }
                }

                VStack(spacing: 16) {
                    ArtworkView(url: album.coverURL ?? album.coverSmallURL, cornerRadius: 16, symbol: "square.stack")
                        .frame(width: 250, height: 250)
                        .shadow(color: (palette.first ?? .black).opacity(0.6), radius: 30, y: 16)
                        .appearAnimation()

                    VStack(spacing: 5) {
                        Text(album.title).font(.title2.bold()).multilineTextAlignment(.center)
                        if let id = album.artistID ?? info?.artistID {
                            NavigationLink {
                                ArtistDetailView(artist: Artist(id: id, name: album.artist))
                            } label: {
                                Text(album.artist).font(.title3.weight(.medium)).foregroundStyle(Theme.accent)
                            }
                            .buttonStyle(PressableStyle(scale: 0.96))
                        } else {
                            Text(album.artist).font(.title3.weight(.medium)).foregroundStyle(Theme.accent)
                        }
                        if let date = (info ?? album).releaseDate, !tracks.isEmpty {
                            Text("\(String(date.prefix(4))) · \(tracks.count) songs · \(totalMinutes) min")
                                .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                                .transition(.opacity)
                        }
                    }
                    .appearAnimation(index: 1)

                    CollectionActions(tracks: tracks)
                        .appearAnimation(index: 2)
                }
                .padding(.horizontal)
                .padding(.top, -200)

                VStack(spacing: 14) {
                    if let error {
                        EmptyStateView(symbol: "wifi.exclamationmark", title: "Couldn't load album", message: error)
                    } else if tracks.isEmpty {
                        ForEach(0..<8, id: \.self) { _ in SkeletonRow() }
                    }
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, number: index + 1, showArtwork: false, showDuration: true, index: index) {
                            player.play(tracks, startAt: index)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.top, 22)
                .padding(.bottom, 30)
            }
        }
        .bottomBarInset()
        .background(Theme.background.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            if palette.isEmpty {
                let colors = await ImageLoader.shared.palette(for: album.coverSmallURL ?? album.coverURL)
                withAnimation(Motion.fade) { palette = colors }
            }
            guard tracks.isEmpty else { return }
            do {
                let (a, t) = try await DeezerAPI.shared.album(album.id)
                withAnimation(Motion.smooth) {
                    info = a
                    tracks = t
                }
            } catch {
                withAnimation(Motion.fade) { self.error = error.localizedDescription }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("albumDetail")
    }
}

// MARK: - Artist

struct ArtistDetailView: View {
    let artist: Artist
    @State private var info: Artist?
    @State private var top: [Track] = []
    @State private var albums: [Album] = []
    @State private var loaded = false
    @State private var showAllSongs = false
    @EnvironmentObject private var player: PlayerController

    private var shown: Artist { info ?? artist }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                StretchyHeader(height: 360) {
                    ZStack(alignment: .bottomLeading) {
                        ArtworkView(url: shown.pictureURL ?? artist.pictureSmallURL, cornerRadius: 0, symbol: "person.fill")
                        LinearGradient(colors: [.clear, .clear, Theme.background.opacity(0.7), Theme.background],
                                       startPoint: .top, endPoint: .bottom)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(shown.name)
                                .font(.system(size: 38, weight: .heavy))
                                .lineLimit(2)
                                .minimumScaleFactor(0.6)
                            if let fans = shown.fanCount {
                                Text("\(fans.formatted(.number.notation(.compactName))) monthly fans")
                                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button {
                            Haptics.medium()
                            player.play(top)
                        } label: {
                            Image(systemName: "play.fill")
                                .font(.title2.bold())
                                .foregroundStyle(.white)
                                .frame(width: 60, height: 60)
                                .background(Theme.accentGradient, in: Circle())
                                .shadow(color: Theme.accent.opacity(0.5), radius: 14, y: 6)
                        }
                        .buttonStyle(PressableStyle(scale: 0.9))
                        .disabled(top.isEmpty)
                        .opacity(top.isEmpty ? 0.5 : 1)
                    }
                    .padding(.horizontal)
                    .appearAnimation()
                }

                if !loaded {
                    VStack(spacing: 14) { ForEach(0..<5, id: \.self) { _ in SkeletonRow() } }
                        .padding(.horizontal)
                }

                if !top.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .lastTextBaseline) {
                            SectionHeader("Top Songs")
                            if top.count > 5 {
                                Button(showAllSongs ? "Show Less" : "See All") {
                                    Haptics.selection()
                                    withAnimation(Motion.smooth) { showAllSongs.toggle() }
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                            }
                        }
                        ForEach(Array(top.prefix(showAllSongs ? 25 : 5).enumerated()), id: \.element.id) { index, track in
                            TrackRow(track: track, index: index) { player.play(top, startAt: index) }
                        }
                    }
                    .padding(.horizontal)
                }

                if !albums.isEmpty {
                    Shelf(title: "Albums") {
                        ForEach(albums) { album in
                            NavigationLink {
                                AlbumDetailView(album: withArtist(album))
                            } label: {
                                CoverCard(title: album.title,
                                          subtitle: album.releaseDate.map { String($0.prefix(4)) } ?? "",
                                          url: album.coverSmallURL ?? album.coverURL)
                            }
                            .buttonStyle(PressableStyle(scale: 0.96))
                        }
                    }
                }
            }
            .padding(.bottom, 30)
        }
        .bottomBarInset()
        .background(Theme.background.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            guard !loaded else { return }
            async let i = try? DeezerAPI.shared.artist(artist.id)
            async let t = try? DeezerAPI.shared.artistTopTracks(artist.id)
            async let a = try? DeezerAPI.shared.artistAlbums(artist.id)
            let (ii, tt, aa) = await (i, t, a)
            withAnimation(Motion.smooth) {
                info = ii
                top = tt ?? []
                albums = aa ?? []
                loaded = true
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("artistDetail")
    }

    private func withArtist(_ album: Album) -> Album {
        var a = album
        if a.artist.isEmpty { a.artist = shown.name }
        a.artistID = a.artistID ?? artist.id
        return a
    }
}
