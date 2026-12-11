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

    func loadCharts() async {
        guard chartTracks.isEmpty else { return }
        async let t = try? DeezerAPI.shared.chartTracks()
        async let a = try? DeezerAPI.shared.chartAlbums()
        chartTracks = await t ?? []
        chartAlbums = await a ?? []
    }

    func search() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            tracks = []; albums = []; artists = []; error = nil
            return
        }
        // Debounce typing.
        try? await Task.sleep(nanoseconds: 350_000_000)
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
}

struct SearchView: View {
    @StateObject private var model = SearchModel()
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var network: NetworkMonitor

    var body: some View {
        List {
            if !network.isOnlinePublished {
                OfflineBanner().listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            if model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                discover
            } else {
                Section {
                    Picker("Scope", selection: $model.scope) {
                        ForEach(SearchScope.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                results
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Search")
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Songs, albums, artists")
        .autocorrectionDisabled()
        .task(id: "\(model.query)|\(model.scope.rawValue)") { await model.search() }
        .task { await model.loadCharts() }
        .refreshable { await model.search() }
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        if model.isSearching && currentResultsEmpty {
            HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear).listRowSeparator(.hidden)
        } else if let error = model.error {
            EmptyStateView(symbol: "wifi.exclamationmark", title: "Search failed", message: error)
                .listRowBackground(Color.clear)
        } else if currentResultsEmpty {
            EmptyStateView(symbol: "magnifyingglass", title: "No results", message: "Try a different spelling or keyword.")
                .listRowBackground(Color.clear)
        } else {
            switch model.scope {
            case .songs:
                ForEach(Array(model.tracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track) { player.play(model.tracks, startAt: index) }
                        .listRowBackground(Color.clear)
                }
            case .albums:
                ForEach(model.albums) { album in
                    NavigationLink { AlbumDetailView(album: album) } label: { AlbumRow(album: album) }
                        .listRowBackground(Color.clear)
                }
            case .artists:
                ForEach(model.artists) { artist in
                    NavigationLink { ArtistDetailView(artist: artist) } label: { ArtistRow(artist: artist) }
                        .listRowBackground(Color.clear)
                }
            }
        }
    }

    private var currentResultsEmpty: Bool {
        switch model.scope {
        case .songs: return model.tracks.isEmpty
        case .albums: return model.albums.isEmpty
        case .artists: return model.artists.isEmpty
        }
    }

    // MARK: Discover

    @ViewBuilder private var discover: some View {
        if !library.recent.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(library.recent) { track in
                            Button { player.play(library.recent, startAt: library.recent.firstIndex(of: track) ?? 0) } label: {
                                CoverCard(title: track.title, subtitle: track.artist,
                                          url: track.artworkSmallURL ?? track.artworkURL, width: 130)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } header: { SectionHeader("Recently Played") }
        }
        if !model.chartAlbums.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(model.chartAlbums) { album in
                            NavigationLink { AlbumDetailView(album: album) } label: {
                                CoverCard(title: album.title, subtitle: album.artist, url: album.coverSmallURL ?? album.coverURL)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } header: { SectionHeader("Top Albums") }
        }
        if !model.chartTracks.isEmpty {
            Section {
                ForEach(Array(model.chartTracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track) { player.play(model.chartTracks, startAt: index) }
                        .listRowBackground(Color.clear)
                }
            } header: { SectionHeader("Top Songs") }
        } else if network.isOnlinePublished {
            HStack { Spacer(); ProgressView(); Spacer() }
                .padding(.top, 40)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }
}

struct SectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title)
            .font(.title2.bold())
            .foregroundStyle(.primary)
            .textCase(nil)
            .padding(.top, 8)
    }
}

struct AlbumRow: View {
    let album: Album
    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: album.coverSmallURL ?? album.coverURL, cornerRadius: 6, symbol: "square.stack")
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(album.title).lineLimit(1)
                Text([album.artist, album.releaseDate.map { String($0.prefix(4)) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

struct ArtistRow: View {
    let artist: Artist
    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: artist.pictureSmallURL ?? artist.pictureURL, cornerRadius: 28, symbol: "person.fill")
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(artist.name).lineLimit(1)
                if let fans = artist.fanCount {
                    Text("\(fans.formatted(.number.notation(.compactName))) fans")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}
