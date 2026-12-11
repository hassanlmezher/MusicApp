import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var network: NetworkMonitor

    @State private var showNewPlaylist = false
    @State private var newPlaylistName = ""
    @State private var showSpotifyImport = false

    var body: some View {
        List {
            if !network.isOnlinePublished {
                OfflineBanner().listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            Section {
                NavigationLink {
                    LikedSongsView()
                } label: {
                    LibraryTile(symbol: "heart.fill", color: Theme.accent, title: "Liked Songs", count: library.liked.count)
                }
                NavigationLink {
                    DownloadsView()
                } label: {
                    LibraryTile(symbol: "arrow.down.circle.fill", color: .green, title: "Downloads",
                                count: downloads.downloaded.count,
                                badge: downloads.activeCount > 0 ? "\(downloads.activeCount) in progress" : nil)
                }
            }
            .listRowBackground(Color.clear)

            Section {
                Button {
                    newPlaylistName = ""
                    showNewPlaylist = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus")
                            .font(.title3.bold())
                            .foregroundStyle(Theme.accent)
                            .frame(width: 56, height: 56)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                        Text("New Playlist").foregroundStyle(Theme.accent)
                    }
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)

                Button {
                    showSpotifyImport = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.title3.bold())
                            .foregroundStyle(.green)
                            .frame(width: 56, height: 56)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                        Text("Import from Spotify").foregroundStyle(.green)
                    }
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)

                ForEach(library.playlists) { playlist in
                    NavigationLink {
                        PlaylistDetailView(playlistID: playlist.id)
                    } label: {
                        PlaylistRow(playlist: playlist)
                    }
                    .listRowBackground(Color.clear)
                }
                .onDelete { library.deletePlaylists(at: $0) }
            } header: {
                SectionHeader("Playlists")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Library")
        .alert("New Playlist", isPresented: $showNewPlaylist) {
            TextField("Name", text: $newPlaylistName)
            Button("Cancel", role: .cancel) {}
            Button("Create") { library.createPlaylist(named: newPlaylistName) }
        }
        .sheet(isPresented: $showSpotifyImport) { SpotifyImportView() }
    }
}

struct LibraryTile: View {
    let symbol: String
    let color: Color
    let title: String
    let count: Int
    var badge: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(LinearGradient(colors: [color, color.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(badge ?? "\(count) songs").font(.subheadline).foregroundStyle(badge == nil ? Color.secondary : Theme.accent)
            }
        }
    }
}

struct PlaylistRow: View {
    let playlist: Playlist
    var body: some View {
        HStack(spacing: 12) {
            PlaylistMosaic(tracks: playlist.tracks).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(playlist.name).lineLimit(1)
                Text("\(playlist.tracks.count) songs").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

struct PlaylistMosaic: View {
    let tracks: [Track]
    var body: some View {
        let covers = Array(uniqueCovers.prefix(4))
        Group {
            if covers.count >= 4 {
                GeometryReader { geo in
                    let s = geo.size.width / 2
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            ArtworkView(track: covers[0], cornerRadius: 0).frame(width: s, height: s)
                            ArtworkView(track: covers[1], cornerRadius: 0).frame(width: s, height: s)
                        }
                        HStack(spacing: 0) {
                            ArtworkView(track: covers[2], cornerRadius: 0).frame(width: s, height: s)
                            ArtworkView(track: covers[3], cornerRadius: 0).frame(width: s, height: s)
                        }
                    }
                }
            } else if let first = covers.first {
                ArtworkView(track: first, cornerRadius: 0)
            } else {
                ArtworkView(url: nil, cornerRadius: 0, symbol: "music.note.list")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var uniqueCovers: [Track] {
        var seen = Set<String>()
        return tracks.filter { t in
            let key = t.artworkSmallURL?.absoluteString ?? t.id
            return seen.insert(key).inserted
        }
    }
}

// MARK: - Track list screens

/// Shared track list with offline filter, Play/Shuffle/Download-all actions.
struct TrackListScreen<Header: View>: View {
    let title: String
    let tracks: [Track]
    var emptySymbol = "music.note"
    var emptyTitle = "Nothing here yet"
    var emptyMessage = ""
    var onDelete: ((IndexSet, [Track]) -> Void)?
    var onMove: ((IndexSet, Int) -> Void)?
    @ViewBuilder var header: () -> Header

    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var network: NetworkMonitor
    @AppStorage("library.offlineOnly") private var offlineOnly = false

    private var visible: [Track] {
        (offlineOnly || !network.isOnlinePublished) ? tracks.filter { downloads.state(for: $0) == .downloaded } : tracks
    }

    private var deleteAction: ((IndexSet) -> Void)? {
        guard let onDelete else { return nil }
        let source = visible
        return { offsets in onDelete(offsets, source) }
    }

    var body: some View {
        List {
            VStack(spacing: 14) {
                header()
                CollectionActions(tracks: visible)
                Toggle(isOn: $offlineOnly) {
                    Label("Downloaded only", systemImage: "arrow.down.circle")
                        .font(.subheadline)
                }
                .tint(Theme.accent)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if visible.isEmpty {
                EmptyStateView(symbol: emptySymbol, title: emptyTitle, message: emptyMessage)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            ForEach(Array(visible.enumerated()), id: \.element.id) { index, track in
                TrackRow(track: track) { player.play(visible, startAt: index) }
                    .listRowBackground(Color.clear)
            }
            .onDelete(perform: deleteAction)
            .onMove(perform: (onMove != nil && visible.count == tracks.count) ? onMove : nil)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct LikedSongsView: View {
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        TrackListScreen(title: "Liked Songs", tracks: library.liked,
                        emptySymbol: "heart", emptyTitle: "No liked songs",
                        emptyMessage: "Tap the heart on any song to save it here.",
                        onDelete: { offsets, source in library.removeLiked(at: offsets, in: source) }) {
            LibraryTile(symbol: "heart.fill", color: Theme.accent, title: "Liked Songs", count: library.liked.count)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct DownloadsView: View {
    @EnvironmentObject private var downloads: DownloadManager
    @State private var sizeText = ""
    @State private var confirmDeleteAll = false

    var body: some View {
        TrackListScreen(title: "Downloads", tracks: downloads.downloaded,
                        emptySymbol: "arrow.down.circle", emptyTitle: "No downloads",
                        emptyMessage: "Download songs, albums or playlists to listen in Airplane Mode.",
                        onDelete: { offsets, source in
                            offsets.map { source[$0] }.forEach { downloads.delete($0) }
                        }) {
            HStack {
                LibraryTile(symbol: "arrow.down.circle.fill", color: .green, title: "Downloads",
                            count: downloads.downloaded.count)
                Spacer()
                Text(sizeText).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .toolbar {
            if !downloads.downloaded.isEmpty {
                Menu {
                    Button("Remove All Downloads", role: .destructive) { confirmDeleteAll = true }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .confirmationDialog("Remove all downloads?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("Remove All", role: .destructive) { downloads.deleteAll(); updateSize() }
        }
        .onAppear(perform: updateSize)
        .onChange(of: downloads.downloaded.count) { _ in updateSize() }
    }

    private func updateSize() {
        let bytes = LocalStore.offlineSizeBytes()
        sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

struct PlaylistDetailView: View {
    let playlistID: UUID
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        if let playlist = library.playlist(playlistID) {
            TrackListScreen(title: playlist.name, tracks: playlist.tracks,
                            emptySymbol: "music.note.list", emptyTitle: "Empty playlist",
                            emptyMessage: "Add songs from Search using the ••• menu.",
                            onDelete: { offsets, source in
                                let ids = Set(offsets.map { source[$0].id })
                                let absolute = IndexSet(playlist.tracks.enumerated().filter { ids.contains($0.element.id) }.map(\.offset))
                                library.removeTracks(at: absolute, from: playlistID)
                            },
                            onMove: { from, to in library.moveTracks(from: from, to: to, in: playlistID) }) {
                HStack(spacing: 14) {
                    PlaylistMosaic(tracks: playlist.tracks).frame(width: 96, height: 96)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(playlist.name).font(.title2.bold()).lineLimit(2)
                        Text("\(playlist.tracks.count) songs").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    EditButton()
                    Menu {
                        Button { newName = playlist.name; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                        Button(role: .destructive) {
                            dismiss()
                            library.delete(playlistID)
                        } label: { Label("Delete Playlist", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .alert("Rename Playlist", isPresented: $renaming) {
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) {}
                Button("Save") { library.rename(playlistID, to: newName) }
            }
        } else {
            EmptyStateView(symbol: "music.note.list", title: "Playlist deleted", message: "")
        }
    }
}

// MARK: - Add to playlist

struct AddToPlaylistSheet: View {
    let tracks: [Track]
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("New playlist name", text: $newName)
                            .submitLabel(.done)
                            .onSubmit(create)
                        Button("Create", action: create)
                            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("Your Playlists") {
                    ForEach(library.playlists) { playlist in
                        Button {
                            library.add(tracks, to: playlist.id)
                            dismiss()
                        } label: {
                            PlaylistRow(playlist: playlist)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle(tracks.count == 1 ? "Add \"\(tracks[0].title)\"" : "Add \(tracks.count) Songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func create() {
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        library.createPlaylist(named: newName, tracks: tracks)
        dismiss()
    }
}
