import Foundation
import PodcastCore

/// Keeps the library manifest in `UserDefaults` and mirrors it to iCloud key-value storage when the device is
/// signed in to iCloud. The listener's private iCloud is the only place it goes.
///
/// Writes are debounced: `scheduleWrite()` waits `debounce` (2 s) for changes to settle, then asks `source`
/// for this device's view of the library, merges it with what is stored (so resume points from other devices are
/// kept) and saves. Changes from other devices arrive through `didChangeExternallyNotification`, are merged in, and
/// are passed to `onExternalChange`.
@MainActor
public final class ManifestStore {
    public static let key = "library.manifest"

    public private(set) var manifest: LibraryManifest
    /// This device's library as a manifest. Without one, writes keep the stored manifest as it is.
    public var source: (() -> LibraryManifest)?
    /// Called on the main actor with the merged manifest after another device changed it.
    public var onExternalChange: ((LibraryManifest) -> Void)?
    /// Whether the iCloud mirror is in use (the device is signed in to iCloud).
    public var isMirroring: Bool { cloud != nil }

    private let defaults: UserDefaults
    private let cloud: NSUbiquitousKeyValueStore?
    private let debounce: Duration
    private var pendingWrite: Task<Void, Never>?
    private var observer: NSObjectProtocol?

    /// - Parameter cloud: the iCloud store, or nil for local-only. Defaults to iCloud when the device is signed in.
    public init(defaults: UserDefaults = .standard, cloud: NSUbiquitousKeyValueStore? = ManifestStore.availableCloudStore(),
                debounce: Duration = .seconds(2)) {
        self.defaults = defaults
        self.cloud = cloud
        self.debounce = debounce
        let local = defaults.data(forKey: Self.key).flatMap { try? LibraryManifest.decode($0) }
        let remote = cloud?.data(forKey: Self.key).flatMap { try? LibraryManifest.decode($0) }
        switch (local, remote) {
        case let (l?, r?): manifest = l.merge(r)
        case let (l?, nil): manifest = l
        case let (nil, r?): manifest = r
        case (nil, nil): manifest = LibraryManifest(updatedAt: Date(timeIntervalSince1970: 0))
        }
        if let cloud {
            observer = NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                              object: cloud, queue: .main) { [weak self] note in
                let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
                let keys = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String]
                MainActor.assumeIsolated { self?.cloudChanged(reason: reason, keys: keys) }
            }
            cloud.synchronize()
        }
    }

    /// The iCloud key-value store when the device is signed in to iCloud, else nil.
    public nonisolated static func availableCloudStore() -> NSUbiquitousKeyValueStore? {
        FileManager.default.ubiquityIdentityToken == nil ? nil : .default
    }

    // MARK: Writing

    /// Writes this device's library after `debounce`; further calls in that time push the write back.
    public func scheduleWrite() {
        pendingWrite?.cancel()
        let delay = debounce
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.writeNow()
        }
    }

    /// Writes immediately (for example when the app goes to the background).
    public func flush() {
        guard pendingWrite != nil else { return }
        writeNow()
    }

    private func writeNow() {
        pendingWrite?.cancel()
        pendingWrite = nil
        guard let local = source?() else { return }
        // This device's subscriptions and queue are current; positions merge with other devices' newer ones.
        var merged = local.merge(manifest)
        merged.queue = local.queue
        merged.updatedAt = max(local.updatedAt, manifest.updatedAt)
        save(merged)
    }

    /// Records an unfollow straight away, so the next write (which merges with the stored manifest) cannot bring the
    /// show back, and other devices drop it.
    public func recordRemoval(feedURL: String) {
        var m = manifest
        m.recordRemoval(feedURL: feedURL)
        m.updatedAt = Date()
        save(m)
    }

    /// Replaces the stored manifest (used after a rebuild or merge has been applied).
    public func save(_ m: LibraryManifest) {
        // Kept exactly as stored (whole-second dates), so equal manifests compare equal across launches.
        guard let data = try? m.encoded(), let stored = try? LibraryManifest.decode(data) else { return }
        guard stored != manifest || defaults.data(forKey: Self.key) == nil else { return }
        manifest = stored
        defaults.set(data, forKey: Self.key)
        cloud?.set(data, forKey: Self.key)
    }

    // MARK: Reading

    private func cloudChanged(reason: Int?, keys: [String]?) {
        if let keys, !keys.contains(Self.key) { return }
        if reason == NSUbiquitousKeyValueStoreQuotaViolationChange { return } // nothing new to read
        guard let data = cloud?.data(forKey: Self.key), let remote = try? LibraryManifest.decode(data) else { return }
        receive(remote)
    }

    /// Merges a manifest from another device and reports the result. Exposed for tests.
    public func receive(_ remote: LibraryManifest) {
        guard let data = try? manifest.merge(remote).encoded(), let merged = try? LibraryManifest.decode(data) else { return }
        manifest = merged
        defaults.set(data, forKey: Self.key)
        onExternalChange?(merged)
    }
}
