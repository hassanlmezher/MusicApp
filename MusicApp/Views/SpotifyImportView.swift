import SwiftUI
import UIKit

/// Drives the "Import from Spotify" sheet: read the playlist, match every song to the catalog,
/// then save it as a normal library playlist (and optionally queue every song for offline download).
@MainActor
final class SpotifyImportModel: ObservableObject {
    struct Summary {
        let playlistID: UUID
        let name: String
        let total: Int
        let unmatched: Int
    }

    @Published var link = ""
    @Published var name = ""
    @Published var downloadAfterImport = true
    @Published private(set) var playlist: SpotifyPlaylist?
    @Published private(set) var isFetching = false
    @Published private(set) var isImporting = false
    @Published private(set) var matchedCount = 0
    @Published private(set) var summary: Summary?
    @Published var errorMessage: String?

    private var work: Task<Void, Never>?
    private static let maxConcurrentMatches = 4

    var canFetch: Bool { !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isFetching && !isImporting }

    func fetch() {
        guard canFetch else { return }
        errorMessage = nil
        playlist = nil
        summary = nil
        isFetching = true
        let input = link
        work = Task {
            do {
                let result = try await SpotifyService.shared.playlist(from: input)
                playlist = result
                name = result.name
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
            isFetching = false
        }
    }

    func startImport(library: LibraryStore, downloads: DownloadManager) {
        guard let playlist, !isImporting else { return }
        isImporting = true
        matchedCount = 0
        errorMessage = nil
        let songs = playlist.tracks
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? playlist.name : name
        let download = downloadAfterImport

        work = Task {
            let results = await matchAll(songs)
            guard !Task.isCancelled else { isImporting = false; return }

            // Same song listed twice (or two Spotify versions of one recording) → keep the first.
            var seen = Set<String>()
            let tracks = results.map(\.track).filter { seen.insert($0.id).inserted }
            let created = library.createPlaylist(named: finalName, tracks: tracks)
            if download { downloads.download(tracks) }

            summary = Summary(playlistID: created.id, name: created.name, total: tracks.count,
                              unmatched: results.filter { !$0.matched }.count)
            isImporting = false
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    func cancel() {
        work?.cancel()
        work = nil
        isFetching = false
        isImporting = false
    }

    func reset() {
        cancel()
        link = ""
        name = ""
        playlist = nil
        summary = nil
        errorMessage = nil
    }

    /// Matches songs a few at a time (Deezer allows ~10 requests/s), keeping playlist order.
    private func matchAll(_ songs: [SpotifyTrack]) async -> [SpotifyMatcher.Result] {
        await withTaskGroup(of: (Int, SpotifyMatcher.Result).self) { group in
            var out = [SpotifyMatcher.Result?](repeating: nil, count: songs.count)
            var next = 0
            func addNext() {
                guard next < songs.count else { return }
                let index = next
                let song = songs[index]
                next += 1
                group.addTask {
                    let result = await SpotifyMatcher.match(song)
                    return (index, result)
                }
            }
            for _ in 0..<min(Self.maxConcurrentMatches, songs.count) { addNext() }
            while let item = await group.next() {
                out[item.0] = item.1
                matchedCount += 1
                if Task.isCancelled { group.cancelAll(); break }
                addNext()
            }
            return out.compactMap { $0 }
        }
    }
}

struct SpotifyImportView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = SpotifyImportModel()
    @FocusState private var linkFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                if let summary = model.summary {
                    doneSection(summary)
                } else if model.isImporting, let playlist = model.playlist {
                    progressSection(playlist)
                } else {
                    linkSection
                    if let playlist = model.playlist { previewSections(playlist) }
                }
                if model.summary == nil && !model.isImporting {
                    SpotifyKeysSection()
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Import from Spotify")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.summary == nil ? "Cancel" : "Done") {
                        model.cancel()
                        dismiss()
                    }
                }
            }
            .interactiveDismissDisabled(model.isImporting)
            .onAppear { prefillFromClipboard() }
        }
    }

    // MARK: Sections

    private var linkSection: some View {
        Section {
            HStack {
                TextField("Spotify playlist link", text: $model.link)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .focused($linkFocused)
                    .onSubmit { model.fetch() }
                if model.link.isEmpty {
                    Button("Paste") {
                        if let text = UIPasteboard.general.string { model.link = text }
                    }
                    .buttonStyle(.borderless)
                } else {
                    Button { model.link = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Clear link")
                }
            }
            Button {
                linkFocused = false
                model.fetch()
            } label: {
                HStack {
                    Text(model.isFetching ? "Reading playlist…" : "Find Playlist")
                    Spacer()
                    if model.isFetching { ProgressView() }
                }
            }
            .disabled(!model.canFetch)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("In Spotify, open a public playlist, tap Share → Copy link, then paste it here.")
                if let error = model.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
            }
        }
    }

    @ViewBuilder
    private func previewSections(_ playlist: SpotifyPlaylist) -> some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "music.note.list")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(LinearGradient(colors: [.green, .green.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.name).font(.headline).lineLimit(2)
                    Text([playlist.owner, "\(playlist.tracks.count) songs"].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if let notice = playlist.notice {
                Label(notice, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            } else if playlist.mayBeTruncated {
                Label("Spotify's public page shows only the first \(SpotifyService.embedLimit) songs. Add your Spotify API keys below to import the whole playlist.",
                      systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(playlist.tracks.prefix(5), id: \.self) { song in
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).lineLimit(1)
                    Text(song.artists.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if playlist.tracks.count > 5 {
                Text("+ \(playlist.tracks.count - 5) more").font(.footnote).foregroundStyle(.secondary)
            }
        }

        Section {
            TextField("Playlist name", text: $model.name)
            Toggle("Download all songs for offline", isOn: $model.downloadAfterImport)
                .tint(Theme.accent)
            Button {
                model.startImport(library: library, downloads: downloads)
            } label: {
                Text("Import \(playlist.tracks.count) Songs")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(filled: true))
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        } footer: {
            Text("Each song is matched to the catalog so it plays, downloads and shows lyrics like any other song.")
        }
    }

    private func progressSection(_ playlist: SpotifyPlaylist) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("Matching songs…").font(.headline)
                ProgressView(value: Double(model.matchedCount), total: Double(max(playlist.tracks.count, 1)))
                    .tint(Theme.accent)
                Text("\(model.matchedCount) of \(playlist.tracks.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            Button("Stop Import", role: .destructive) { model.cancel() }
        } footer: {
            Text("Keep this screen open until matching finishes.")
        }
    }

    private func doneSection(_ summary: SpotifyImportModel.Summary) -> some View {
        Section {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.green)
                Text("Imported \(summary.total) songs").font(.title3.bold())
                Text("“\(summary.name)” is now in your Library.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if model.downloadAfterImport {
                    Label("Downloading for offline in the background", systemImage: "arrow.down.circle")
                        .font(.footnote)
                        .foregroundStyle(Theme.accent)
                }
                if summary.unmatched > 0 {
                    Text("\(summary.unmatched) songs weren't in the catalog and were added using Spotify's title and artist.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            Button("Import Another Playlist") { model.reset() }
        }
    }

    private func prefillFromClipboard() {
        guard model.link.isEmpty, UIPasteboard.general.hasURLs || UIPasteboard.general.hasStrings else { return }
        // Reading the clipboard shows iOS's paste banner, so only do it when a Spotify link is likely there.
        if let text = UIPasteboard.general.string, text.contains("spotify") {
            model.link = text
        }
    }
}

/// Optional Spotify developer keys, kept in the Keychain.
private struct SpotifyKeysSection: View {
    @State private var clientID = ""
    @State private var clientSecret = ""
    @State private var saved = SpotifyCredentials.load() != nil
    @State private var expanded = false

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $expanded) {
                if saved {
                    Label("API keys saved", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    Button("Remove API Keys", role: .destructive) {
                        SpotifyCredentials.clear()
                        saved = false
                    }
                } else {
                    TextField("Client ID", text: $clientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Client Secret", text: $clientSecret)
                    Button("Save Keys") {
                        SpotifyCredentials.save(.init(clientID: clientID.trimmingCharacters(in: .whitespaces),
                                                      clientSecret: clientSecret.trimmingCharacters(in: .whitespaces)))
                        clientSecret = ""
                        saved = SpotifyCredentials.load() != nil
                    }
                    .disabled(clientID.trimmingCharacters(in: .whitespaces).isEmpty
                              || clientSecret.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } label: {
                Label("Playlists over 100 songs", systemImage: "key")
            }
        } footer: {
            if expanded {
                Text("Optional. Create a free app at developer.spotify.com/dashboard and paste its Client ID and Client Secret. The app then reads every song in the playlist. Keys stay in this iPhone's Keychain.")
            }
        }
    }
}
