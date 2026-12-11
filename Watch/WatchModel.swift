import Foundation
import Observation
import WatchConnectivity
import WidgetKit
import UIKit
import PodcastCore

/// The Watch's view of the iPhone: the snapshot the iPhone last sent (kept in the Watch's own App Group container so
/// the complications can read it), and the commands sent back. The Watch is a remote: the iPhone plays.
@MainActor
@Observable
final class WatchModel: NSObject {
    static let shared = WatchModel()

    private(set) var snapshot: SharedSnapshot
    private(set) var isReachable = false
    /// Set when a command could not reach the iPhone; cleared by the next one that does.
    private(set) var problem: LocalizedStringResource?
    /// Bumped when artwork arrives, so images reload.
    private(set) var artworkVersion = 0
    /// The Now Playing screen, opened after starting something from a list or a complication.
    var showNowPlaying = false

    @ObservationIgnored let files: SharedSnapshotStore?
    @ObservationIgnored private var requested = Set<String>()

    override init() {
        files = SharedSnapshotStore.appGroup()
        snapshot = files?.read() ?? .empty
        super.init()
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // MARK: Reading

    var nowPlaying: SharedSnapshot.NowPlaying? { snapshot.nowPlaying }

    func image(_ name: String?) -> UIImage? {
        _ = artworkVersion
        guard let name, let url = files?.artworkURL(name) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    // MARK: Commands

    /// Sends a command to the iPhone. Play/pause and seeks show at once; the iPhone's next snapshot confirms them.
    func send(_ command: WatchCommand) {
        applyOptimistically(command)
        switch command {
        case .playEpisode, .playLatest, .playStation, .resume: showNowPlaying = true
        default: break
        }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            problem = "Open Akroasi on your iPhone, or bring it closer."
            return
        }
        problem = nil
        session.sendMessage(command.message, replyHandler: { reply in
            let ok = reply["ok"] as? Bool ?? false
            Task { @MainActor in if !ok { self.problem = "Nothing to play." } }
        }, errorHandler: { _ in
            Task { @MainActor in self.problem = "Couldn't reach your iPhone." }
        })
    }

    private func applyOptimistically(_ command: WatchCommand) {
        guard var np = snapshot.nowPlaying else { return }
        let now = Date()
        let position = np.position(at: now, since: snapshot.updatedAt)
        switch command {
        case .togglePlayPause: np.isPlaying.toggle()
        case .skipBack: np.episode.position = max(0, position - np.skipBack)
        case .skipForward: np.episode.position = min(np.episode.duration > 0 ? np.episode.duration : .infinity, position + np.skipForward)
        case let .seek(to): np.episode.position = to
        default: return
        }
        if case .togglePlayPause = command { np.episode.position = position }
        var s = snapshot
        s.nowPlaying = np
        s.updatedAt = now
        snapshot = s
    }

    // MARK: Receiving

    fileprivate func received(_ data: Data) {
        guard let s = try? SharedSnapshot.decode(data) else { return }
        snapshot = s
        if let files {
            _ = try? files.write(s)
            files.pruneArtwork(keeping: s.artworkFiles)
            let missing = s.artworkFiles.filter { !files.hasArtwork($0) && !requested.contains($0) }
            if !missing.isEmpty, WCSession.default.isReachable {
                requested.formUnion(missing)
                WCSession.default.sendMessage(WatchCommand.sendArtwork(names: Array(missing)).message, replyHandler: nil) { _ in
                    Task { @MainActor in self.requested.subtract(missing) }
                }
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    fileprivate func receivedArtwork(_ data: Data, name: String) {
        guard name.hasPrefix("art-"), name.hasSuffix(".jpg"), !name.contains("/") else { return }
        try? files?.saveArtwork(data, name: name)
        requested.remove(name)
        artworkVersion += 1
        WidgetCenter.shared.reloadAllTimelines()
    }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext[WatchCommand.snapshotKey] as? Data
        let reachable = session.isReachable
        Task { @MainActor in
            self.isReachable = reachable
            if let context { self.received(context) }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isReachable = reachable
            if reachable { self.problem = nil; self.requested.removeAll() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let data = context[WatchCommand.snapshotKey] as? Data else { return }
        Task { @MainActor in self.received(data) }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The file is deleted when this returns: read it now.
        guard let name = file.metadata?["name"] as? String, let data = try? Data(contentsOf: file.fileURL) else { return }
        Task { @MainActor in self.receivedArtwork(data, name: name) }
    }
}
