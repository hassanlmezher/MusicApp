import SwiftUI

enum SearchScope: String, CaseIterable, Identifiable {
    case songs = "Songs", albums = "Albums", artists = "Artists"
    var id: String { rawValue }
}

@MainActor
final class SearchModel: ObservableObject {
    @Published var query = ""
    @Published var scope: SearchScope = .songs
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var albums: [Album] = []
    @Published private(set) var artists: [Artist] = []
    @Published private(set) var isSearching = false
    @Published private(set) var error: String?

    @Published private(set) var chartTracks: [Track] = []
    @Published private(set) var chartAlbums: [Album] = []
    @Published private(set) var genres: [Genre] = []
    @Published private(set) var homeError: String?

    func loadHome(force: Bool = false) async {
        guard force || chartTracks.isEmpty else { return }
        async let t = try? DeezerAPI.shared.chartTracks()
        async let a = try? DeezerAPI.shared.chartAlbums()
        async let g = try? DeezerAPI.shared.genres()
        let (tracks, albums, genres) = await (t, a, g)
        withAnimation(Motion.smooth) {
            chartTracks = tracks ?? chartTracks
            chartAlbums = albums ?? chartAlbums
            self.genres = genres ?? self.genres
            homeError = (tracks == nil && chartTracks.isEmpty) ? "Couldn't load charts. Pull to retry." : nil
        }
    }

    func search() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            tracks = []; albums = []; artists = []; error = nil
            return
        }
        try? await Task.sleep(nanoseconds: 320_000_000) // debounce typing
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            switch scope {
            case .songs: tracks = try await DeezerAPI.shared.searchTracks(q)
            case .albums: albums = try await DeezerAPI.shared.searchAlbums(q)
            case .artists: artists = try await DeezerAPI.shared.searchArtists(q)
            }
            error = nil
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            self.error = error.localizedDescription
        }
    }

    var currentResultsEmpty: Bool {
        switch scope {
        case .songs: return tracks.isEmpty
        case .albums: return albums.isEmpty
        case .artists: return artists.isEmpty
        }
    }
}

struct SearchView: View {
    @StateObject private var model = SearchModel()
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var network: NetworkMonitor

    private var isQueryEmpty: Bool { model.query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                if !network.isOnlinePublished {
                    OfflineBanner().padding(.horizontal).padding(.bottom, 8)
                }
                if isQueryEmpty {
                    BrowseHome(model: model)
                        .transition(.opacity)
                } else {
                    ScopePicker(selection: $model.scope)
                        .padding(.horizontal)
                        .padding(.vertical, 10)
                    results
                        .transition(.opacity)
                }
            }
            .padding(.bottom, 24)
            .animation(Motion.fade, value: isQueryEmpty)
            .animation(Motion.smooth, value: network.isOnlinePublished)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(isQueryEmpty ? "Browse" : "Search")
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Songs, albums, artists")
        .autocorrectionDisabled()
        .task(id: "\(model.query)|\(model.scope.rawValue)") { await model.search() }
        .task { await model.loadHome() }
        .refreshable {
            if isQueryEmpty { await model.loadHome(force: true) } else { await model.search() }
        }
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        if model.isSearching && model.currentResultsEmpty {
            VStack(spacing: 16) {
                ForEach(0..<8, id: \.self) { _ in SkeletonRow() }
            }
            .padding(.horizontal)
            .padding(.top, 6)
        } else if let error = model.error {
            EmptyStateView(symbol: "wifi.exclamationmark", title: "Search failed", message: error)
        } else if model.currentResultsEmpty {
            EmptyStateView(symbol: "magnifyingglass", title: "No results", message: "Try a different spelling or keyword.")
        } else {
            VStack(spacing: 12) {
                switch model.scope {
                case .songs:
                    ForEach(Array(model.tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, index: index) { player.play(model.tracks, startAt: index) }
                    }
                case .albums:
                    ForEach(Array(model.albums.enumerated()), id: \.element.id) { index, album in
                        NavigationLink { AlbumDetailView(album: album) } label: { AlbumRow(album: album) }
                            .buttonStyle(RowPressStyle())
                            .appearAnimation(index: index)
                    }
                case .artists:
                    ForEach(Array(model.artists.enumerated()), id: \.element.id) { index, artist in
                        NavigationLink { ArtistDetailView(artist: artist) } label: { ArtistRow(artist: artist) }
                            .buttonStyle(RowPressStyle())
                            .appearAnimation(index: index)
                    }
                }
            }
            .padding(.horizontal)
            .id(model.scope)
        }
    }
}

// MARK: - Scope picker

struct ScopePicker: View {
    @Binding var selection: SearchScope
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 6) {
            ForEach(SearchScope.allCases) { scope in
                let selected = selection == scope
                Button {
                    guard !selected else { return }
                    Haptics.selection()
                    withAnimation(Motion.snappy) { selection = scope }
                } label: {
                    Text(scope.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? Color.white : Color.secondary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background {
                            if selected {
                                Capsule().fill(Theme.accentGradient)
                                    .matchedGeometryEffect(id: "scope", in: ns)
                                    .shadow(color: Theme.accent.opacity(0.35), radius: 8, y: 3)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle(scale: 0.95))
                .accessibilityIdentifier("scope-\(scope.rawValue)")
            }
            Spacer()
        }
        .padding(4)
        .background(Capsule().fill(Color.white.opacity(0.06)))
    }
}

// MARK: - Browse home

private struct BrowseHome: View {
    @ObservedObject var model: SearchModel
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var library: LibraryStore

    private let genreColumns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            if let hero = model.chartTracks.first {
                HeroCard(track: hero) { player.play(model.chartTracks, startAt: 0) }
                    .padding(.horizontal)
                    .padding(.top, 4)
                    .appearAnimation()
            } else if let error = model.homeError {
                EmptyStateView(symbol: "wifi.exclamationmark", title: "Offline?", message: error)
            } else {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 230)
                    .shimmer()
                    .padding(.horizontal)
            }

            if !library.recent.isEmpty {
                Shelf(title: "Recently Played") {
                    ForEach(Array(library.recent.enumerated()), id: \.element.id) { index, track in
                        Button {
                            Haptics.selection()
                            player.play(library.recent, startAt: index)
                        } label: {
                            CoverCard(title: track.title, subtitle: track.artist,
                                      url: track.artworkSmallURL ?? track.artworkURL, width: 132)
                        }
                        .buttonStyle(PressableStyle(scale: 0.96))
                    }
                }
            }

            if model.chartTracks.count > 1 {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader("Top Songs", subtitle: "Most played right now").padding(.horizontal)
                    TopSongsGrid(tracks: Array(model.chartTracks.dropFirst().prefix(20))) { index in
                        player.play(Array(model.chartTracks.dropFirst()), startAt: index)
                    }
                }
            }

            if !model.genres.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader("Browse by Genre").padding(.horizontal)
                    LazyVGrid(columns: genreColumns, spacing: 12) {
                        ForEach(Array(model.genres.enumerated()), id: \.element.id) { index, genre in
                            NavigationLink { GenreView(genre: genre, color: Theme.tilePalette[index % Theme.tilePalette.count]) } label: {
                                GenreTile(genre: genre, color: Theme.tilePalette[index % Theme.tilePalette.count])
                            }
                            .buttonStyle(PressableStyle(scale: 0.96))
                            .appearAnimation(index: index)
                        }
                    }
                    .padding(.horizontal)
                }
            }

            if !model.chartAlbums.isEmpty {
                Shelf(title: "Top Albums") {
                    ForEach(model.chartAlbums) { album in
                        NavigationLink { AlbumDetailView(album: album) } label: {
                            CoverCard(title: album.title, subtitle: album.artist, url: album.coverSmallURL ?? album.coverURL)
                        }
                        .buttonStyle(PressableStyle(scale: 0.96))
                    }
                }
            }
        }
    }
}

/// Large featured card for the #1 chart song.
private struct HeroCard: View {
    let track: Track
    let play: () -> Void

    var body: some View {
        Button {
            Haptics.medium()
            play()
        } label: {
            ZStack(alignment: .bottomLeading) {
                ArtworkView(track: track, large: true, cornerRadius: 0)
                    .frame(height: 240)
                    .frame(maxWidth: .infinity)
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.2), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("#1 TODAY")
                            .font(.caption.weight(.heavy)).kerning(1.2)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Theme.accentGradient, in: Capsule())
                        Text(track.title).font(.title.bold()).lineLimit(2)
                        Text(track.artist).font(.headline).foregroundStyle(.white.opacity(0.75))
                    }
                    Spacer()
                    Image(systemName: "play.fill")
                        .font(.title3.bold())
                        .foregroundStyle(.black)
                        .frame(width: 52, height: 52)
                        .background(Circle().fill(.white))
                        .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
                }
                .foregroundStyle(.white)
                .padding(18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.stroke))
            .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .accessibilityIdentifier("heroCard")
    }
}

/// Horizontal shelf of cards.
struct Shelf<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) { content() }
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
        }
    }
}

/// Apple-Music-style paged grid: 4 ranked songs per column.
private struct TopSongsGrid: View {
    let tracks: [Track]
    let play: (Int) -> Void
    @EnvironmentObject private var player: PlayerController

    private let rows = Array(repeating: GridItem(.fixed(58), spacing: 10), count: 4)

    var body: some View {
        GeometryReader { geo in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: rows, spacing: 16) {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        Button {
                            Haptics.selection()
                            play(index)
                        } label: {
                            HStack(spacing: 12) {
                                ArtworkView(track: track, cornerRadius: 8).frame(width: 54, height: 54)
                                Text("\(index + 2)")
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                if player.current?.id == track.id {
                                    NowPlayingBars(animating: player.isPlaying).frame(width: 14, height: 12)
                                }
                            }
                            .frame(width: geo.size.width - 64)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RowPressStyle())
                        .accessibilityIdentifier("topSong")
                    }
                }
                .padding(.horizontal)
            }
        }
        .frame(height: 4 * 58 + 3 * 10)
    }
}

private struct GenreTile: View {
    let genre: Genre
    let color: Color

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [color, color.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
            ArtworkView(url: genre.pictureURL, cornerRadius: 8, symbol: "music.quarternote.3")
                .frame(width: 70, height: 70)
                .rotationEffect(.degrees(22))
                .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
                .offset(x: 18, y: 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            Text(genre.name)
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .padding(14)
        }
        .frame(height: 100)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Genre detail

struct GenreView: View {
    let genre: Genre
    let color: Color
    @State private var tracks: [Track] = []
    @State private var albums: [Album] = []
    @State private var loaded = false
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(colors: [color, color.opacity(0.3), Theme.background], startPoint: .top, endPoint: .bottom)
                        .frame(height: 220)
                    VStack(alignment: .leading, spacing: 14) {
                        Text(genre.name).font(.largeTitle.bold())
                        CollectionActions(tracks: tracks)
                    }
                    .padding()
                }
                if !albums.isEmpty {
                    Shelf(title: "Top Albums") {
                        ForEach(albums) { album in
                            NavigationLink { AlbumDetailView(album: album) } label: {
                                CoverCard(title: album.title, subtitle: album.artist, url: album.coverSmallURL ?? album.coverURL)
                            }
                            .buttonStyle(PressableStyle(scale: 0.96))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader("Top Songs")
                    if !loaded {
                        ForEach(0..<6, id: \.self) { _ in SkeletonRow() }
                    }
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, index: index) { player.play(tracks, startAt: index) }
                    }
                }
                .padding(.horizontal)
            }
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard !loaded else { return }
            async let t = try? DeezerAPI.shared.genreChartTracks(genre.id)
            async let a = try? DeezerAPI.shared.genreChartAlbums(genre.id)
            let (tr, al) = await (t, a)
            withAnimation(Motion.smooth) {
                tracks = tr ?? []
                albums = al ?? []
                loaded = true
            }
        }
    }
}

// MARK: - Rows

struct AlbumRow: View {
    let album: Album
    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: album.coverSmallURL ?? album.coverURL, cornerRadius: 8, symbol: "square.stack")
                .frame(width: 58, height: 58)
                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(album.title).font(.body.weight(.medium)).lineLimit(1)
                Text([album.artist, album.releaseDate.map { String($0.prefix(4)) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .foregroundStyle(.primary)
        .contentShape(Rectangle())
    }
}

struct ArtistRow: View {
    let artist: Artist
    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: artist.pictureSmallURL ?? artist.pictureURL, cornerRadius: 29, symbol: "person.fill")
                .frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 3) {
                Text(artist.name).font(.body.weight(.medium)).lineLimit(1)
                if let fans = artist.fanCount {
                    Text("\(fans.formatted(.number.notation(.compactName))) fans")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .foregroundStyle(.primary)
        .contentShape(Rectangle())
    }
}
