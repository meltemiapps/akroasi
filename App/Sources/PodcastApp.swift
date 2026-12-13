import SwiftUI
import SwiftData
import PodcastStore
import PodcastPlayback

@main
struct PodcastApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif
    @State private var model = AppModel.shared
    @AppStorage(SettingsKey.skin) private var skinRaw = Skin.aegean.rawValue
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if os(macOS)
        TextKeyPassthrough.install()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            #if os(tvOS)
            TVRootView()
                .environment(model)
                .environment(model.player)
                .skinned(Skin(stored: skinRaw))
                .modelContainer(model.container)
                .task {
                    // The manifest is this Apple TV's source of record: rebuild from it before refreshing.
                    await model.rebuildFromManifestIfNeeded()
                    await model.refreshAll()
                }
            #else
            RootView()
                .environment(model)
                .environment(model.player)
                .environment(model.downloads)
                .skinned(Skin(stored: skinRaw))
                .modelContainer(model.container)
                .task {
                    #if os(iOS)
                    appDelegate.downloads = model.downloads
                    #endif
                    await model.refreshAll()
                }
            #endif
        }
        // Leaving the foreground: write any pending manifest change now rather than after the debounce,
        // and save the playback position to disk, since the app may be quit straight after.
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                model.manifests.flush()
                model.player.saveProgress()
                model.store.commit()
            }
        }
        #if os(macOS)
        .defaultSize(width: 1200, height: 800) // room for the sidebar, the list and the window-wide player bar
        #endif
        #if !os(tvOS)
        .commands { PlayerCommands(model: model) }
        #endif

        #if os(macOS)
        Settings {
            NavigationStack { SettingsView() }
                .environment(model)
                .environment(model.player)
                .environment(model.downloads)
                .skinned(Skin(stored: skinRaw))
                .modelContainer(model.container)
                .frame(minWidth: 520, minHeight: 600)
        }
        #endif
    }
}

#if os(iOS)
import UIKit

final class AppDelegate: UIResponder, UIApplicationDelegate {
    var downloads: DownloadManager?
    private var editingText = false

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        MainActor.assumeIsolated { downloads?.backgroundCompletionHandler = completionHandler }
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // While text is being edited, the arrow keys belong to the text; otherwise to playback.
        let center = NotificationCenter.default
        for (name, editing) in [(UITextField.textDidBeginEditingNotification, true), (UITextField.textDidEndEditingNotification, false),
                                (UITextView.textDidBeginEditingNotification, true), (UITextView.textDidEndEditingNotification, false)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.editingText = editing
                    UIMenuSystem.main.setNeedsRebuild()
                }
            }
        }
        return true
    }

    /// iPadOS gives plain arrow keys to keyboard focus navigation before menu commands, so ←/→ from the
    /// Playback menu never reached the player inside the Now Playing sheet. Let them win, except while typing.
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .main, let root = builder.menu(for: .root) else { return }
        let priority = !editingText
        for case let menu as UIMenu in root.children {
            builder.replaceChildren(ofMenu: menu.identifier) { $0.map { Self.prioritizingArrows($0, priority) } }
        }
    }

    private static func prioritizingArrows(_ element: UIMenuElement, _ priority: Bool) -> UIMenuElement {
        if let command = element as? UIKeyCommand,
           command.input == UIKeyCommand.inputLeftArrow || command.input == UIKeyCommand.inputRightArrow {
            command.wantsPriorityOverSystemBehavior = priority
            return command
        }
        if let menu = element as? UIMenu {
            return menu.replacingChildren(menu.children.map { prioritizingArrows($0, priority) })
        }
        return element
    }
}
#endif

#if !os(tvOS)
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
#endif
