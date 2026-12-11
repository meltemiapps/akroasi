import Foundation
import SwiftData
import PodcastCore

extension LibraryStore {
    /// The library as a manifest: every followed show, Up Next, resume points for unfinished episodes and recently
    /// finished ones. Unfollows are not in it: `ManifestStore.recordRemoval` adds them as they happen.
    public func manifest(updatedAt: Date = Date()) -> LibraryManifest {
        let subscriptions = allShows().map {
            LibraryManifest.Subscription(feedURL: $0.feedURLString, podcastGUID: $0.podcastGUID, addedAt: $0.subscribedAt,
                                         playbackSpeed: $0.playbackSpeed, skipIntroSeconds: $0.skipIntroSeconds,
                                         skipOutroSeconds: $0.skipOutroSeconds, isFavourite: $0.isFavourite)
        }
        let queue = queue().compactMap(Self.ref)
        let positions = episodes(.inProgress, limit: LibraryManifest.maxPositions * 2).compactMap { ep -> LibraryManifest.Position? in
            guard let ref = Self.ref(ep) else { return nil }
            return .init(episode: ref, seconds: ep.position, updatedAt: ep.lastPlayedAt ?? ep.publishedAt ?? Date(timeIntervalSince1970: 0))
        }
        // Recently finished episodes travel too, so other devices mark them played instead of offering to resume.
        let finished = episodes(.played, limit: LibraryManifest.maxPositions).compactMap { ep -> LibraryManifest.Position? in
            guard let ref = Self.ref(ep), let at = ep.lastPlayedAt else { return nil }
            return .init(episode: ref, seconds: 0, updatedAt: at, finished: true)
        }
        return LibraryManifest(updatedAt: updatedAt, subscriptions: subscriptions, queue: queue, positions: positions + finished)
    }

    private static func ref(_ ep: Episode) -> LibraryManifest.EpisodeRef? {
        guard let feed = ep.show?.feedURLString, !ep.guid.isEmpty else { return nil }
        return .init(feedURL: feed, episodeID: ep.guid)
    }

    /// Applies unfollows, per-show settings, resume points, finished episodes and (optionally) Up Next from a
    /// manifest to shows already in the library. Shows not yet followed are skipped: `LibraryRebuild` fetches them first. Safe to run repeatedly.
    /// A resume point is taken only when it is newer than this device's own.
    public func applyManifestState(_ m: LibraryManifest, includeQueue: Bool) {
        // Unfollows from other devices: a show followed here before the unfollow goes. One followed here
        // afterwards stays (and wins the next merge).
        for r in m.removed {
            guard let show = allShows().first(where: { $0.feedURLString.lowercased() == r.feedURL.lowercased() }),
                  show.subscribedAt <= r.removedAt else { continue }
            context.delete(show)
        }
        let shows = Dictionary(allShows().map { ($0.feedURLString.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        for s in m.subscriptions {
            guard let show = shows[s.feedURL.lowercased()] else { continue }
            show.playbackSpeed = s.playbackSpeed
            show.skipIntroSeconds = s.skipIntroSeconds
            show.skipOutroSeconds = s.skipOutroSeconds
            show.isFavourite = s.isFavourite
            if s.addedAt.timeIntervalSince1970 > 0, s.addedAt < show.subscribedAt { show.subscribedAt = s.addedAt }
        }
        for p in m.positions {
            guard let ep = episode(for: p.episode, shows: shows) else { continue }
            if let mine = ep.lastPlayedAt, mine >= p.updatedAt { continue }
            if p.finished {
                ep.isPlayed = true
                ep.position = ep.duration
                ep.lastPlayedAt = p.updatedAt
                continue
            }
            if ep.isPlayed { continue }
            ep.position = max(0, p.seconds)
            ep.lastPlayedAt = p.updatedAt
        }
        if includeQueue {
            let wanted = m.queue.compactMap { episode(for: $0, shows: shows) }
            let wantedKeys = Set(wanted.map(\.key))
            for ep in queue() where !wantedKeys.contains(ep.key) { ep.queueIndex = -1 }
            for (i, ep) in wanted.enumerated() { ep.queueIndex = i }
        }
        try? context.save()
    }

    /// Feed URLs in the manifest that the library does not follow yet.
    public func missingSubscriptions(in m: LibraryManifest) -> [LibraryManifest.Subscription] {
        let known = Set(allShows().map { $0.feedURLString.lowercased() })
        var seen = Set<String>()
        return m.subscriptions.filter {
            let k = $0.feedURL.lowercased()
            return !known.contains(k) && seen.insert(k).inserted
        }
    }

    private func episode(for ref: LibraryManifest.EpisodeRef, shows: [String: Show]) -> Episode? {
        if let ep = episode(key: ref.key) { return ep }
        // Same show under a differently cased URL, or an item identified by its enclosure URL.
        guard let show = shows[ref.feedURL.lowercased()] else { return nil }
        return (show.episodes ?? []).first { $0.guid == ref.episodeID || $0.enclosureURLString == ref.episodeID }
    }
}
