import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var network: NetworkMonitor

    @State private var showNewPlaylist = false
    @State private var newPlaylistName = ""
    @State private var renameTarget: Playlist?
    @State private var renameText = ""
    @State private var showSpotifyImport = false
    @State private var section: LibrarySection = .playlists
    @AppStorage("libraryGrid") private var gridLayout = true

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if !network.isOnlinePublished { OfflineBanner() }

                switch section {
                case .playlists: playlistsSection
                case .history: HistorySection()
                case .stats: StatsSection()
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
            .animation(Motion.smooth, value: section)
        }
        .bottomBarInset()
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .alert("New Playlist", isPresented: $showNewPlaylist) {
            TextField("Name", text: $newPlaylistName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                Haptics.success()
                withAnimation(Motion.smooth) { library.createPlaylist(named: newPlaylistName) }
            }
        }
        .sheet(isPresented: $showSpotifyImport) { SpotifyImportView() }
        .alert("Rename Playlist", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") { if let t = renameTarget { library.rename(t.id, to: renameText) } }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                Text("Library").font(.display(42))
                Spacer()
                if section == .playlists {
                    Button {
                        Haptics.selection()
                        withAnimation(Motion.snappy) { gridLayout.toggle() }
                    } label: {
                        Image(systemName: gridLayout ? "list.bullet" : "square.grid.2x2")
                            .font(.system(size: 15, weight: .bold))
                            .symbolMorph()
                            .frame(width: 38, height: 38)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.12)))
                    }
                    .buttonStyle(PressableStyle(scale: 0.88))
                    .accessibilityLabel(gridLayout ? "Show as list" : "Show as grid")
                    .transition(.scale.combined(with: .opacity))
                }
                Button {
                    Haptics.tap()
                    newPlaylistName = ""
                    showNewPlaylist = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(.white))
                }
                .buttonStyle(PressableStyle(scale: 0.85))
                .accessibilityIdentifier("newPlaylist")
                .accessibilityLabel("New playlist")
            }
            .foregroundStyle(.white)
            .padding(.top, 8)

            HStack(spacing: 8) {
                ForEach(LibrarySection.allCases) { s in
                    ChipButton(symbol: s.symbol, title: s.rawValue, active: s == section) {
                        withAnimation(Motion.smooth) { section = s }
                    }
                    .accessibilityIdentifier("section-\(s.rawValue)")
                }
            }
        }
    }

    @ViewBuilder private var playlistsSection: some View {
                HStack(spacing: 14) {
                    NavigationLink { LikedSongsView() } label: {
                        LibraryTile(symbol: "heart.fill", colors: [Theme.accent, Theme.accentSecondary],
                                    title: "Liked Songs", subtitle: "\(library.liked.count) songs")
                    }
                    .buttonStyle(PressableStyle(scale: 0.96))
                    .accessibilityIdentifier("likedTile")

                    NavigationLink { DownloadsView() } label: {
                        LibraryTile(symbol: "arrow.down.circle.fill",
                                    colors: [Color(red: 0.05, green: 0.68, blue: 0.55), Color(red: 0.1, green: 0.38, blue: 0.85)],
                                    title: "Downloads",
                                    subtitle: downloads.activeCount > 0 ? "\(downloads.activeCount) in progress" : "\(downloads.downloaded.count) songs")
                    }
                    .buttonStyle(PressableStyle(scale: 0.96))
                    .accessibilityIdentifier("downloadsTile")
                }
                .appearAnimation()

                Button {
                    Haptics.tap()
                    showSpotifyImport = true
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "square.and.arrow.down.fill")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(LinearGradient(colors: [Color(red: 0.11, green: 0.73, blue: 0.33), Color(red: 0.05, green: 0.45, blue: 0.22)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Import from Spotify").font(.headline)
                            Text("Paste a playlist link to bring it here").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .foregroundStyle(.primary)
                    .padding(12)
                    .glassCard()
                }
                .buttonStyle(PressableStyle(scale: 0.98))
                .accessibilityIdentifier("spotifyImport")
                .appearAnimation(index: 1)

                if downloads.activeCount > 0 {
                    NavigationLink { DownloadsView() } label: { ActiveDownloadsCard() }
                        .buttonStyle(PressableStyle(scale: 0.98))
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if !library.recent.isEmpty {
                    RecentStrip(tracks: Array(library.recent.prefix(10)))
                        .appearAnimation(index: 1)
                }

                VStack(alignment: .leading, spacing: 14) {
                    Text("Playlists").font(.display(24))

                    if library.playlists.isEmpty {
                        Button {
                            Haptics.tap()
                            newPlaylistName = ""
                            showNewPlaylist = true
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "music.note.list")
                                    .font(.title2)
                                    .foregroundStyle(Theme.accentGradient)
                                    .frame(width: 56, height: 56)
                                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Create your first playlist").font(.headline)
                                    Text("Collect songs and download them together.").font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(14)
                            .glassCard()
                        }
                        .buttonStyle(PressableStyle(scale: 0.98))
                    } else if !gridLayout {
                        VStack(spacing: 10) {
                            ForEach(Array(library.playlists.enumerated()), id: \.element.id) { index, playlist in
                                NavigationLink { PlaylistDetailView(playlistID: playlist.id) } label: {
                                    PlaylistRow(playlist: playlist).foregroundStyle(.primary)
                                }
                                .buttonStyle(RowPressStyle())
                                .contextMenu { playlistMenu(playlist) }
                                .appearAnimation(index: index)
                            }
                        }
                        .transition(.opacity)
                    } else {
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(Array(library.playlists.enumerated()), id: \.element.id) { index, playlist in
                                NavigationLink { PlaylistDetailView(playlistID: playlist.id) } label: {
                                    PlaylistCard(playlist: playlist)
                                }
                                .buttonStyle(PressableStyle(scale: 0.96))
                                .contextMenu { playlistMenu(playlist) }
                                .appearAnimation(index: index)
                            }
                        }
                    }
                }
    }

    @ViewBuilder private func playlistMenu(_ playlist: Playlist) -> some View {
        Button { renameText = playlist.name; renameTarget = playlist } label: { Label("Rename", systemImage: "pencil") }
        Button(role: .destructive) { withAnimation(Motion.smooth) { library.delete(playlist.id) } } label: {
            Label("Delete Playlist", systemImage: "trash")
        }
    }
}

enum LibrarySection: String, CaseIterable, Identifiable {
    case playlists = "Playlists", history = "History", stats = "Stats"
    var id: String { rawValue }
    var symbol: String { ["music.note.list", "clock.arrow.circlepath", "chart.bar.fill"][Self.allCases.firstIndex(of: self)!] }
}

/// Everything you've played recently, newest first.
private struct HistorySection: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if library.recent.isEmpty {
                EmptyStateView(symbol: "clock", title: "No history yet", message: "Songs you play show up here.")
            } else {
                HStack {
                    Text("Recently played").font(.display(24))
                    Spacer()
                    Button {
                        Haptics.medium()
                        player.play(library.recent, startAt: 0)
                    } label: {
                        Label("Play all", systemImage: "play.fill").font(.subheadline.weight(.bold)).glassChip()
                    }
                    .buttonStyle(PressableStyle())
                }
                ForEach(Array(library.recent.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track, index: index) { player.play(library.recent, startAt: index) }
                }
            }
        }
        .transition(.opacity)
    }
}

/// Listening stats built from your library on this phone.
private struct StatsSection: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @State private var bytes: Int64 = 0

    private var topArtists: [(name: String, count: Int, track: Track)] {
        var counts: [String: (Int, Track)] = [:]
        for t in library.recent + library.liked {
            let c = counts[t.artist]?.0 ?? 0
            counts[t.artist] = (c + 1, counts[t.artist]?.1 ?? t)
        }
        return counts.map { (name: $0.key, count: $0.value.0, track: $0.value.1) }
            .sorted { $0.count > $1.count }
            .prefix(5)
            .map { $0 }
    }

    private var minutesInHistory: Int { Int(library.recent.reduce(0) { $0 + $1.duration } / 60) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                StatTile(value: "\(library.liked.count)", label: "Liked songs", symbol: "heart.fill", tint: Theme.love)
                StatTile(value: "\(downloads.downloaded.count)", label: "Offline songs", symbol: "arrow.down.circle.fill", tint: Color(red: 0.1, green: 0.7, blue: 0.55))
                StatTile(value: "\(minutesInHistory)", label: "Minutes in history", symbol: "clock.fill", tint: Theme.accent)
                StatTile(value: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file), label: "Storage used", symbol: "internaldrive.fill", tint: Theme.accentSecondary)
            }
            if !topArtists.isEmpty {
                Text("Top artists").font(.display(24)).padding(.top, 6)
                let maxCount = max(1, topArtists.first?.count ?? 1)
                ForEach(Array(topArtists.enumerated()), id: \.element.name) { index, item in
                    HStack(spacing: 12) {
                        Text("\(index + 1)").font(.display(22).monospacedDigit()).foregroundStyle(.secondary).frame(width: 22)
                        ArtworkView(track: item.track, cornerRadius: 22).frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            GeometryReader { geo in
                                Capsule().fill(Theme.accentGradient)
                                    .frame(width: max(8, geo.size.width * CGFloat(item.count) / CGFloat(maxCount)))
                            }
                            .frame(height: 5)
                        }
                        Text("\(item.count)").font(.caption.monospacedDigit().weight(.bold)).foregroundStyle(.secondary)
                    }
                    .appearAnimation(index: index)
                }
            }
        }
        .transition(.opacity)
        .task { bytes = await Task.detached { LocalStore.offlineSizeBytes() }.value }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("statsSection")
    }
}

private struct StatTile: View {
    let value: String
    let label: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(value).font(.display(30)).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.06)))
    }
}

struct LibraryTile: View {
    let symbol: String
    let colors: [Color]
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 50, height: 50)
                .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Spacer(minLength: 18)
            Text(title).font(.headline).foregroundStyle(.white)
            Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.75))
                .contentTransition(.numericText())
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: (colors.first ?? .black).opacity(0.35), radius: 16, y: 8)
    }
}

private struct ActiveDownloadsCard: View {
    @EnvironmentObject private var downloads: DownloadManager

    private var progress: Double {
        let active = downloads.states.values.filter(\.isActive)
        guard !active.isEmpty else { return 0 }
        let sum = active.reduce(0.0) { acc, s in
            if case .downloading(let p) = s { return acc + p }
            if case .finishing = s { return acc + 1 }
            return acc
        }
        return sum / Double(active.count)
    }

    var body: some View {
        HStack(spacing: 14) {
            ProgressRing(progress: progress, lineWidth: 4).frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("Downloading \(downloads.activeCount) song\(downloads.activeCount == 1 ? "" : "s")")
                    .font(.subheadline.weight(.semibold))
                Text("Keeps going in the background").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .foregroundStyle(.primary)
        .padding(14)
        .glassCard()
    }
}

private struct RecentStrip: View {
    let tracks: [Track]
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Recently Played")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        Button {
                            Haptics.selection()
                            player.play(tracks, startAt: index)
                        } label: {
                            CoverCard(title: track.title, subtitle: track.artist,
                                      url: track.artworkSmallURL ?? track.artworkURL, width: 112, track: track)
                        }
                        .buttonStyle(PressableStyle(scale: 0.95))
                    }
                }
                .padding(.bottom, 6)
            }
        }
    }
}

struct PlaylistCard: View {
    let playlist: Playlist

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlaylistMosaic(tracks: playlist.tracks)
                .aspectRatio(1, contentMode: .fit)
                .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text("\(playlist.tracks.count) songs").font(.caption).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
    }
}

struct PlaylistRow: View {
    let playlist: Playlist
    var body: some View {
        HStack(spacing: 12) {
            PlaylistMosaic(tracks: playlist.tracks).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(playlist.name).font(.body.weight(.medium)).lineLimit(1)
                Text("\(playlist.tracks.count) songs").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }
}

struct PlaylistMosaic: View {
    let tracks: [Track]

    var body: some View {
        let covers = Array(uniqueCovers.prefix(4))
        GeometryReader { geo in
            let s = geo.size.width / 2
            Group {
                if covers.count >= 4 {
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
                } else if let first = covers.first {
                    ArtworkView(track: first, cornerRadius: 0)
                } else {
                    ZStack {
                        LinearGradient(colors: [Color(white: 0.2), Color(white: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "music.note.list")
                            .font(.system(size: geo.size.width * 0.3, weight: .semibold))
                            .foregroundStyle(Theme.accentGradient)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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

/// Shared track list with offline filter, Play/Shuffle/Download-all actions and swipe to delete.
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
            VStack(spacing: 18) {
                header()
                    .appearAnimation()
                CollectionActions(tracks: visible)
                    .appearAnimation(index: 1)
                HStack {
                    FilterChip(title: "Downloaded only", symbol: "arrow.down.circle.fill", isOn: $offlineOnly)
                    Spacer()
                }
            }
            .padding(.vertical, 6)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if visible.isEmpty {
                EmptyStateView(symbol: emptySymbol, title: emptyTitle, message: emptyMessage)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            ForEach(Array(visible.enumerated()), id: \.element.id) { index, track in
                TrackRow(track: track, index: index) { player.play(visible, startAt: index) }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            .onDelete(perform: deleteAction)
            .onMove(perform: (onMove != nil && visible.count == tracks.count) ? onMove : nil)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .bottomBarInset()
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .animation(Motion.smooth, value: visible.map(\.id))
    }
}

struct FilterChip: View {
    let title: String
    let symbol: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            Haptics.selection()
            withAnimation(Motion.snappy) { isOn.toggle() }
        } label: {
            Label(title, systemImage: isOn ? symbol : "line.3.horizontal.decrease.circle")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(isOn ? Color.white : Color.secondary)
                .background {
                    Capsule().fill(isOn ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.08)))
                }
        }
        .buttonStyle(PressableStyle(scale: 0.94))
        .accessibilityIdentifier("offlineFilter")
    }
}

/// Large header used by Liked / Downloads / playlist screens.
struct CollectionHeader<Art: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var art: () -> Art

    var body: some View {
        VStack(spacing: 14) {
            art()
                .frame(width: 200, height: 200)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
            VStack(spacing: 4) {
                Text(title).font(.title2.bold()).multilineTextAlignment(.center)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct GradientArt: View {
    let symbol: String
    let colors: [Color]

    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { geo in
                // Symbol scales with the tile so it fits a 54pt speed-dial tile and a full header alike.
                Image(systemName: symbol)
                    .font(.system(size: min(geo.size.width, geo.size.height) * 0.36, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct LikedSongsView: View {
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        TrackListScreen(title: "Liked Songs", tracks: library.liked,
                        emptySymbol: "heart", emptyTitle: "No liked songs",
                        emptyMessage: "Tap the heart on any song to save it here.",
                        onDelete: { offsets, source in library.removeLiked(at: offsets, in: source) }) {
            CollectionHeader(title: "Liked Songs", subtitle: "\(library.liked.count) songs") {
                GradientArt(symbol: "heart.fill", colors: [Theme.accent, Theme.accentSecondary])
            }
        }
    }
}

struct DownloadsView: View {
    @EnvironmentObject private var downloads: DownloadManager
    @State private var sizeText = ""
    @State private var confirmDeleteAll = false

    var body: some View {
        TrackListScreen(title: "Downloads", tracks: downloads.downloaded,
                        emptySymbol: "arrow.down.circle", emptyTitle: "No downloads yet",
                        emptyMessage: "Download songs, albums or playlists to listen in Airplane Mode.",
                        onDelete: { offsets, source in
                            offsets.map { source[$0] }.forEach { downloads.delete($0) }
                        }) {
            CollectionHeader(title: "Downloads",
                             subtitle: "\(downloads.downloaded.count) songs" + (sizeText.isEmpty ? "" : " · \(sizeText)")) {
                GradientArt(symbol: "arrow.down.circle.fill",
                            colors: [Color(red: 0.05, green: 0.68, blue: 0.55), Color(red: 0.1, green: 0.38, blue: 0.85)])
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
        } message: {
            Text("Songs stay in your playlists but won't play offline.")
        }
        .onAppear(perform: updateSize)
        .onChange(of: downloads.downloaded.count) { _ in updateSize() }
    }

    private func updateSize() {
        let bytes = LocalStore.offlineSizeBytes()
        sizeText = bytes > 0 ? ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) : ""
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
                            emptyMessage: "Add songs from Browse using the ••• menu.",
                            onDelete: { offsets, source in
                                let ids = Set(offsets.map { source[$0].id })
                                let absolute = IndexSet(playlist.tracks.enumerated().filter { ids.contains($0.element.id) }.map(\.offset))
                                library.removeTracks(at: absolute, from: playlistID)
                            },
                            onMove: { from, to in library.moveTracks(from: from, to: to, in: playlistID) }) {
                CollectionHeader(title: playlist.name, subtitle: "\(playlist.tracks.count) songs") {
                    PlaylistMosaic(tracks: playlist.tracks)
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
    @EnvironmentObject private var ui: UIState
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "plus")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        TextField("New playlist name", text: $newName)
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit(create)
                        if !newName.trimmingCharacters(in: .whitespaces).isEmpty {
                            Button("Create", action: create)
                                .font(.subheadline.weight(.bold))
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .animation(Motion.snappy, value: newName.isEmpty)
                }
                .listRowBackground(Color.white.opacity(0.05))

                if !library.playlists.isEmpty {
                    Section("Your Playlists") {
                        ForEach(library.playlists) { playlist in
                            Button {
                                Haptics.success()
                                library.add(tracks, to: playlist.id)
                                ui.show("Added to \(playlist.name)", symbol: "music.note.list")
                                dismiss()
                            } label: {
                                PlaylistRow(playlist: playlist)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.white.opacity(0.05))
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.surface.ignoresSafeArea())
            .navigationTitle(tracks.count == 1 ? "Add to Playlist" : "Add \(tracks.count) Songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func create() {
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Haptics.success()
        library.createPlaylist(named: newName, tracks: tracks)
        ui.show("Created \(newName.trimmingCharacters(in: .whitespaces))", symbol: "music.note.list")
        dismiss()
    }
}
