#if os(iOS)
import CarPlay
import UIKit
import Observation
import PodcastCore
import PodcastStore
import PodcastPlayback

/// CarPlay: a tab bar (Up Next, Favourites, Library › show › episodes, Stations, Downloaded) and the system Now
/// Playing screen with a speed button, the listener's skip intervals and the chapter list.
///
/// CarPlay needs Apple's `com.apple.developer.carplay-audio` entitlement. It is compiled in on iPhone always; the
/// entitlement is only in the debug simulator build and, once Apple grants it, in builds with CARPLAY_ENABLED = YES
/// (Config/Base.xcconfig). Without the entitlement iOS never connects this scene.
///
/// Driving rules: lists are capped at `CPListTemplate.maximumItemCount`, there is no text entry, and artwork comes
/// only from what is already on the phone (widget thumbnails or the artwork cache), never fetched per row.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPNowPlayingTemplateObserver {
    private var interfaceController: CPInterfaceController?
    private var lists: [CarPlayMenu.Tab: CPListTemplate] = [:]
    private var downloadedInLibrary = false
    private var connected = false

    @MainActor private var model: AppModel { .shared }

    // MARK: Connection

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        MainActor.assumeIsolated { connect(interfaceController) }
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        MainActor.assumeIsolated {
            connected = false
            CPNowPlayingTemplate.shared.remove(self)
            self.interfaceController = nil
            lists = [:]
        }
    }

    @MainActor private func connect(_ ic: CPInterfaceController) {
        interfaceController = ic
        connected = true
        let (tabs, inLibrary) = CarPlayMenu.tabs(maximum: CPTabBarTemplate.maximumTabCount)
        downloadedInLibrary = inLibrary
        var templates: [CPListTemplate] = []
        for tab in tabs {
            let t = CPListTemplate(title: Self.title(tab), sections: [])
            t.tabTitle = Self.title(tab)
            t.tabImage = UIImage(systemName: Self.symbol(tab))
            t.emptyViewTitleVariants = [Self.emptyTitle(tab)]
            lists[tab] = t
            templates.append(t)
        }
        reload()
        ic.setRootTemplate(CPTabBarTemplate(templates: templates), animated: false, completion: nil)
        configureNowPlaying()
        observe()
    }

    /// Reloads the lists whenever the library or the player changes.
    @MainActor private func observe() {
        guard connected else { return }
        withObservationTracking {
            _ = model.libraryVersion
            _ = model.player.episode?.key
            _ = model.player.isPlaying
            _ = model.player.chapters.count
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.reload()
                self?.configureNowPlaying()
                self?.observe()
            }
        }
    }

    @MainActor private func reload() {
        let limit = CPListTemplate.maximumItemCount
        let playing = model.player.episode?.key
        for (tab, template) in lists {
            let rows = CarPlayMenu.rows(tab, store: model.store, limit: limit, playingKey: playing,
                                        downloadedInLibrary: downloadedInLibrary, downloadedTitle: String(localized: "Downloaded"))
            template.updateSections([CPListSection(items: rows.map(item))])
        }
    }

    // MARK: Rows

    @MainActor private func item(_ row: CarPlayMenu.Row) -> CPListItem {
        let item = CPListItem(text: row.title, detailText: row.detail.isEmpty ? nil : row.detail,
                              image: row.artworkURL.flatMap(Self.cachedArtwork),
                              accessoryImage: nil, accessoryType: row.opensList ? .disclosureIndicator : .none)
        item.isPlaying = row.isPlaying
        item.handler = { [weak self] _, completion in
            MainActor.assumeIsolated { self?.perform(row.action) }
            completion()
        }
        return item
    }

    @MainActor private func perform(_ action: CarPlayMenu.Action) {
        let actions = IntentActions(model: model)
        switch action {
        case let .playEpisode(key):
            try? actions.play(episodeKey: key)
            showNowPlaying()
        case let .playLatest(feedURL):
            try? actions.playLatest(feedURL: feedURL)
            showNowPlaying()
        case let .playStation(id):
            try? actions.playStation(id: id.uuidString)
            showNowPlaying()
        case let .openShow(feedURL):
            let title = model.store.allShows().first { $0.feedURLString == feedURL }?.title ?? ""
            let rows = CarPlayMenu.episodes(of: feedURL, store: model.store, limit: CPListTemplate.maximumItemCount,
                                            playingKey: model.player.episode?.key)
            interfaceController?.pushTemplate(CPListTemplate(title: title, sections: [CPListSection(items: rows.map(item))]),
                                              animated: true, completion: nil)
        case .openDownloaded:
            let rows = CarPlayMenu.rows(.downloaded, store: model.store, limit: CPListTemplate.maximumItemCount,
                                        playingKey: model.player.episode?.key)
            let t = CPListTemplate(title: String(localized: "Downloaded"), sections: [CPListSection(items: rows.map(item))])
            t.emptyViewTitleVariants = [String(localized: "No downloads")]
            interfaceController?.pushTemplate(t, animated: true, completion: nil)
        }
    }

    @MainActor private func showNowPlaying() {
        guard let ic = interfaceController, ic.topTemplate !== CPNowPlayingTemplate.shared else { return }
        ic.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }

    /// Thumbnails the widgets already have, else the app's artwork cache. Never a network request.
    nonisolated static func cachedArtwork(_ url: URL) -> UIImage? {
        if let store = SharedSnapshotStore.appGroup() {
            let file = store.artworkURL(SharedSnapshot.artworkFileName(for: url))
            if let image = UIImage(contentsOfFile: file.path) { return image }
        }
        return ArtworkCache.shared.cachedImage(for: url)
    }

    // MARK: Now Playing

    @MainActor private func configureNowPlaying() {
        let np = CPNowPlayingTemplate.shared
        np.remove(self)
        np.add(self)
        // The chapter list sits where other apps put Up Next.
        np.upNextTitle = String(localized: "Chapters")
        np.isUpNextButtonEnabled = !model.player.chapters.tableOfContents.isEmpty
        np.isAlbumArtistButtonEnabled = false
        let rate = CPNowPlayingPlaybackRateButton { _ in
            MainActor.assumeIsolated { AppModel.shared.player.cycleRate() }
        }
        np.updateNowPlayingButtons([rate])
    }

    func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        MainActor.assumeIsolated { showChapters() }
    }

    func nowPlayingTemplateAlbumArtistButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {}

    @MainActor private func showChapters() {
        let player = model.player
        let current = player.currentChapter?.start
        let items = player.chapters.tableOfContents.prefix(CPListTemplate.maximumItemCount).map { c -> CPListItem in
            let item = CPListItem(text: c.title, detailText: TimeParsing.format(c.start))
            item.isPlaying = c.start == current
            item.handler = { [weak self] _, completion in
                MainActor.assumeIsolated {
                    AppModel.shared.player.seek(to: c.start)
                    self?.interfaceController?.popTemplate(animated: true, completion: nil)
                }
                completion()
            }
            return item
        }
        let t = CPListTemplate(title: String(localized: "Chapters"), sections: [CPListSection(items: Array(items))])
        interfaceController?.pushTemplate(t, animated: true, completion: nil)
    }

    // MARK: Labels

    private static func title(_ tab: CarPlayMenu.Tab) -> String {
        switch tab {
        case .upNext: String(localized: "Up Next")
        case .favourites: String(localized: "Favourites")
        case .library: String(localized: "Library")
        case .stations: String(localized: "Stations")
        case .downloaded: String(localized: "Downloaded")
        }
    }

    private static func symbol(_ tab: CarPlayMenu.Tab) -> String {
        switch tab {
        case .upNext: "text.line.first.and.arrowtriangle.forward"
        case .favourites: "star.fill"
        case .library: "square.stack"
        case .stations: "dot.radiowaves.left.and.right"
        case .downloaded: "arrow.down.circle"
        }
    }

    private static func emptyTitle(_ tab: CarPlayMenu.Tab) -> String {
        switch tab {
        case .upNext: String(localized: "Up Next is empty.")
        case .favourites: String(localized: "Star shows in Akroasi to see them here.")
        case .downloaded: String(localized: "No downloads")
        case .library, .stations: String(localized: "Nothing here")
        }
    }
}
#endif
