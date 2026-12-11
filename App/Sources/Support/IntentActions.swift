#if !os(tvOS)
import Foundation
import PodcastCore
import PodcastStore
import PodcastPlayback

/// What Siri, Shortcuts, the widgets, Control Center, CarPlay and the Watch ask the app to do. Runs in the app's
/// process, possibly launched in the background for the request (so it uses the shared model, never a view).
@MainActor
struct IntentActions {
    let model: AppModel
    static var shared: IntentActions { IntentActions(model: .shared) }

    private var store: LibraryStore { model.store }
    private var player: PlaybackEngine { model.player }

    /// Carries on with the loaded episode; else the most recently played unfinished one; else Up Next.
    func resume() throws {
        if player.episode != nil { player.resume(); return }
        if let ep = store.recentlyPlayed(limit: 20).first(where: { !$0.isPlayed }) ?? store.queue().first {
            model.play(ep)
            return
        }
        throw AkroasiIntentError.nothingToPlay
    }

    func togglePlayPause() throws {
        if player.isPlaying { player.pause() } else { try resume() }
    }

    func playLatest(feedURL: String) throws {
        guard let show = store.allShows().first(where: { $0.feedURLString.lowercased() == feedURL.lowercased() }) else {
            throw AkroasiIntentError.showNotFound
        }
        guard let ep = store.latestEpisode(of: show) else { throw AkroasiIntentError.nothingToPlay }
        model.play(ep)
    }

    func playUpNext() throws {
        guard let first = store.queue().first else { throw AkroasiIntentError.upNextEmpty }
        model.play(first)
    }

    /// Like the station's Play All: queues its episodes (up to 50) and plays the first.
    func playStation(id: String) throws {
        guard let uuid = UUID(uuidString: id), let station = store.station(id: uuid) else { throw AkroasiIntentError.stationNotFound }
        let eps = store.episodes(of: station, limit: 500).prefix(50)
        guard let first = eps.first else { throw AkroasiIntentError.nothingToPlay }
        eps.forEach { store.enqueue($0) }
        model.play(first)
        model.libraryVersion += 1
    }

    func play(episodeKey: String) throws {
        guard let ep = store.episode(key: episodeKey) else { throw AkroasiIntentError.nothingToPlay }
        model.play(ep)
    }

    /// Returns whether the show is now a favourite.
    func toggleFavourite(feedURL: String) throws -> Bool {
        guard let show = store.allShows().first(where: { $0.feedURLString.lowercased() == feedURL.lowercased() }) else {
            throw AkroasiIntentError.showNotFound
        }
        store.setFavourite(show, !show.isFavourite)
        model.libraryVersion += 1
        return show.isFavourite
    }

    func skipForward() { player.skipForward() }
    func skipBack() { player.skipBack() }

    // MARK: Entities

    /// Favourites first, then every other followed show, by title.
    func showEntities() -> [ShowEntity] {
        let all = store.allShows()
        return (all.filter(\.isFavourite) + all.filter { !$0.isFavourite }).map { ShowEntity(id: $0.feedURLString, title: $0.title) }
    }

    func stationEntities() -> [StationEntity] {
        store.allStations().map { StationEntity(id: $0.id.uuidString, title: $0.name) }
    }
}
#endif
