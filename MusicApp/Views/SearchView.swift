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
                    BrowseAll(model: model)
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
        .bottomBarInset()
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Search")
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "What do you want to hear?")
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

// MARK: - Browse all

/// Genre grid shown before you type.
private struct BrowseAll: View {
    @ObservedObject var model: SearchModel
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Browse all").font(.display(24)).padding(.horizontal)
            if model.genres.isEmpty {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(0..<8, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                            .frame(height: 100)
                    }
                }
                .shimmer()
                .padding(.horizontal)
            } else {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Array(model.genres.enumerated()), id: \.element.id) { index, genre in
                        let color = Theme.tilePalette[index % Theme.tilePalette.count]
                        NavigationLink { GenreView(genre: genre, color: color) } label: {
                            GenreTile(genre: genre, color: color)
                        }
                        .buttonStyle(PressableStyle(scale: 0.96))
                        .appearAnimation(index: index)
                    }
                }
                .padding(.horizontal)
            }
        }
        .padding(.top, 6)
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

/// Paged grid: 4 ranked songs per column.
struct TopSongsGrid: View {
    let tracks: [Track]
    var startRank = 1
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
                                Text("\(index + startRank)")
                                    .font(.display(20).monospacedDigit())
                                    .foregroundStyle(index + startRank <= 3 ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.45)))
                                    .frame(width: 26)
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
                .font(.display(20))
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
                        Text(genre.name).font(.display(44))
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
        .bottomBarInset()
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
