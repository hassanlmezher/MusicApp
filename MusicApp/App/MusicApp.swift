import AVFoundation
import SwiftUI
import UIKit

@main
struct MusicAppMain: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var player = PlayerController.shared
    @StateObject private var library = LibraryStore.shared
    @StateObject private var downloads = DownloadManager.shared
    @StateObject private var network = NetworkMonitor.shared
    @StateObject private var ui = UIState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(player)
                .environmentObject(library)
                .environmentObject(downloads)
                .environmentObject(network)
                .environmentObject(ui)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background { library.saveNow(); ListeningStats.shared.saveNow() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        application.beginReceivingRemoteControlEvents()
        LocalStore.clearStreamCache()
        _ = DownloadManager.shared
        _ = PlayerController.shared
        // Fix missing / low-res covers of existing downloads now, and again whenever we come back online.
        ArtworkBackfill.shared.start()
        return true
    }

    /// iOS relaunches the app in the background when offline downloads finish.
    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == DownloadManager.sessionIdentifier else { completionHandler(); return }
        DownloadManager.shared.backgroundCompletionHandler = completionHandler
    }

    func applicationWillTerminate(_ application: UIApplication) {
        LibraryStore.shared.saveNow()
        ListeningStats.shared.saveNow()
    }
}

/// Global UI flags.
@MainActor
final class UIState: ObservableObject {
    @Published var showPlayer = false
    @Published var playlistSheet: TrackBatch?
    @Published var toast: Toast?

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        var symbol: String
        var message: String
        var isError = false
    }

    func show(_ message: String, symbol: String = "checkmark.circle.fill") {
        toast = Toast(symbol: symbol, message: message)
    }
}
