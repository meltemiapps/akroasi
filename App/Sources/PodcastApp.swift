import SwiftUI
import SwiftData
import PodcastStore
import PodcastPlayback

@main
struct PodcastApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif
    @State private var model = AppModel()
    @AppStorage(SettingsKey.skin) private var skinRaw = Skin.standard.rawValue

    init() {
        #if os(macOS)
        TextKeyPassthrough.install()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(model.player)
                .environment(model.downloads)
                .skinned(Skin(rawValue: skinRaw) ?? .standard)
                .modelContainer(model.container)
                .task {
                    #if os(iOS)
                    appDelegate.downloads = model.downloads
                    #endif
                    await model.refreshAll()
                }
        }
        .commands { PlayerCommands(model: model) }

        #if os(macOS)
        Settings {
            NavigationStack { SettingsView() }
                .environment(model)
                .environment(model.player)
                .environment(model.downloads)
                .skinned(Skin(rawValue: skinRaw) ?? .standard)
                .modelContainer(model.container)
                .frame(minWidth: 520, minHeight: 600)
        }
        #endif
    }
}

#if os(iOS)
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    var downloads: DownloadManager?

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        MainActor.assumeIsolated { downloads?.backgroundCompletionHandler = completionHandler }
    }
}
#endif

/// Menu bar and keyboard shortcuts: Space play/pause, arrows to skip, Cmd+F to search the transcript.
struct PlayerCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandMenu("Playback") {
            Button("Play/Pause") { model.player.togglePlayPause() }
                .keyboardShortcut(.space, modifiers: [])
            Button("Skip Back") { model.player.skipBack() }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button("Skip Forward") { model.player.skipForward() }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Divider()
            Button("Previous Chapter") { model.player.previousChapter() }
                .keyboardShortcut(.leftArrow, modifiers: [.command])
            Button("Next Chapter") { model.player.nextChapter() }
                .keyboardShortcut(.rightArrow, modifiers: [.command])
            Button("Change Speed") { model.player.cycleRate() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Divider()
            Button("Show Now Playing") { model.showNowPlaying = true }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Search Transcript") {
                model.showNowPlaying = true
                model.transcriptSearchRequested = true
            }
            .keyboardShortcut("f", modifiers: [.command])
        }
        CommandGroup(after: .newItem) {
            Button("Refresh All Podcasts") { Task { await model.refreshAll() } }
                .keyboardShortcut("r", modifiers: [.command])
        }
    }
}
