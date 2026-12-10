import Foundation
import PodcastCore

/// Rebuilds a library from a manifest: follows each show it lists by fetching the feed (at most four at a time),
/// then restores per-show settings, resume points and Up Next. Shows already followed are not fetched again,
/// so running it twice changes nothing the second time.
@MainActor
public struct LibraryRebuild {
    /// Fetches and parses one feed. The app passes `FeedService.fetchFeed`, which goes through `PrivacyHTTPClient`.
    public typealias Fetch = @Sendable (URL) async throws -> (ParsedFeed, PrivacyHTTPClient.Validators?)

    public static let maxConcurrentFetches = 4

    public struct Result: Equatable, Sendable {
        public var added = 0
        public var failed: [String] = []
        public var alreadyFollowed = 0
    }

    private let store: LibraryStore
    private let fetch: Fetch

    public init(store: LibraryStore, fetch: @escaping Fetch) {
        self.store = store
        self.fetch = fetch
    }

    /// Whether a device should rebuild at launch: its library is empty and the manifest is not.
    public static func isNeeded(store: LibraryStore, manifest: LibraryManifest) -> Bool {
        store.allShows().isEmpty && !manifest.subscriptions.isEmpty
    }

    @discardableResult
    public func run(_ manifest: LibraryManifest) async -> Result {
        let missing = store.missingSubscriptions(in: manifest)
        var result = Result(alreadyFollowed: manifest.subscriptions.count - missing.count)
        let fetch = self.fetch
        // Each show is stored under the manifest's URL, not a redirect target, so episode keys match the other device's.
        await withTaskGroup(of: (Int, Swift.Result<(ParsedFeed, PrivacyHTTPClient.Validators?), Error>).self) { group in
            var next = 0
            func addNext() {
                guard next < missing.count else { return }
                let i = next
                next += 1
                guard let url = URL(string: missing[i].feedURL) else {
                    group.addTask { (i, .failure(URLError(.badURL))) }
                    return
                }
                group.addTask {
                    do { return (i, .success(try await fetch(url))) } catch { return (i, .failure(error)) }
                }
            }
            for _ in 0..<Self.maxConcurrentFetches { addNext() }
            for await (i, outcome) in group {
                let sub = missing[i]
                switch outcome {
                case let .success((feed, validators)):
                    if let url = URL(string: sub.feedURL), store.show(feedURL: url) == nil {
                        store.subscribe(feedURL: url, feed: feed, validators: validators)
                        result.added += 1
                    } else {
                        result.alreadyFollowed += 1
                    }
                case .failure:
                    result.failed.append(sub.feedURL)
                }
                addNext()
            }
        }
        store.applyManifestState(manifest, includeQueue: true)
        return result
    }
}
