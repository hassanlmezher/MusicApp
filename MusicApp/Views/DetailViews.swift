import SwiftUI

// MARK: - Album

struct AlbumDetailView: View {
    let album: Album
    @State private var tracks: [Track] = []
    @State private var info: Album?
    @State private var error: String?
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        List {
            VStack(spacing: 14) {
                ArtworkView(url: album.coverURL ?? album.coverSmallURL, cornerRadius: 14, symbol: "square.stack")
                    .frame(width: 240, height: 240)
                    .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
                VStack(spacing: 4) {
                    Text(album.title).font(.title2.bold()).multilineTextAlignment(.center)
                    if let id = album.artistID ?? info?.artistID {
                        NavigationLink {
                            ArtistDetailView(artist: Artist(id: id, name: album.artist))
                        } label: {
                            Text(album.artist).font(.title3).foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(album.artist).font(.title3).foregroundStyle(Theme.accent)
                    }
                    if let date = (info ?? album).releaseDate {
                        Text("\(String(date.prefix(4))) · \(tracks.count) songs")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                CollectionActions(tracks: tracks)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if let error {
                EmptyStateView(symbol: "wifi.exclamationmark", title: "Couldn't load album", message: error)
                    .listRowBackground(Color.clear)
            } else if tracks.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            }
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                TrackRow(track: track, number: index + 1, showArtwork: false) {
                    player.play(tracks, startAt: index)
                }
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard tracks.isEmpty else { return }
            do {
                let (a, t) = try await DeezerAPI.shared.album(album.id)
                info = a
                tracks = t
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - Artist

struct ArtistDetailView: View {
    let artist: Artist
    @State private var info: Artist?
    @State private var top: [Track] = []
    @State private var albums: [Album] = []
    @State private var loaded = false
    @EnvironmentObject private var player: PlayerController

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        List {
            VStack(spacing: 12) {
                ArtworkView(url: (info ?? artist).pictureURL ?? artist.pictureSmallURL, cornerRadius: 110, symbol: "person.fill")
                    .frame(width: 220, height: 220)
                    .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
                Text((info ?? artist).name).font(.largeTitle.bold()).multilineTextAlignment(.center)
                if let fans = (info ?? artist).fanCount {
                    Text("\(fans.formatted(.number.notation(.compactName))) fans").font(.subheadline).foregroundStyle(.secondary)
                }
                CollectionActions(tracks: top)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if !loaded {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            }

            if !top.isEmpty {
                Section {
                    ForEach(Array(top.prefix(10).enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track) { player.play(top, startAt: index) }
                            .listRowBackground(Color.clear)
                    }
                } header: { SectionHeader("Top Songs") }
            }

            if !albums.isEmpty {
                Section {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(albums) { album in
                            NavigationLink {
                                AlbumDetailView(album: withArtist(album))
                            } label: {
                                GeometryReader { geo in
                                    CoverCard(title: album.title,
                                              subtitle: album.releaseDate.map { String($0.prefix(4)) } ?? "",
                                              url: album.coverSmallURL ?? album.coverURL,
                                              width: geo.size.width)
                                }
                                .aspectRatio(0.78, contentMode: .fit)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: { SectionHeader("Albums") }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard !loaded else { return }
            async let i = try? DeezerAPI.shared.artist(artist.id)
            async let t = try? DeezerAPI.shared.artistTopTracks(artist.id)
            async let a = try? DeezerAPI.shared.artistAlbums(artist.id)
            info = await i
            top = await t ?? []
            albums = await a ?? []
            loaded = true
        }
    }

    private func withArtist(_ album: Album) -> Album {
        var a = album
        if a.artist.isEmpty { a.artist = (info ?? artist).name }
        a.artistID = a.artistID ?? artist.id
        return a
    }
}
