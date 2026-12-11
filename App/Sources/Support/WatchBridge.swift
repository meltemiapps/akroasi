#if os(iOS)
import Foundation
import WatchConnectivity
import PodcastCore

/// The iPhone's end of the Apple Watch link (WatchConnectivity: device to device, through the pairing; no server).
/// It sends the shared snapshot as the application context whenever the widgets get a new one, sends artwork
/// thumbnails the Watch asks for, and carries out the Watch's commands with the same actions as Siri and CarPlay.
/// Nothing happens unless a Watch with the app installed is paired.
@MainActor
final class WatchBridge: NSObject {
    private let model: AppModel
    private let files: SharedSnapshotStore?
    private var lastSent: Data?

    init(model: AppModel, files: SharedSnapshotStore? = .appGroup()) {
        self.model = model
        self.files = files
        super.init()
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Sends the snapshot to the Watch (latest wins; delivered when the Watch next wakes).
    func send(_ snapshot: SharedSnapshot) {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              let data = try? snapshot.encoded(), data != lastSent else { return }
        do {
            try session.updateApplicationContext([WatchCommand.snapshotKey: data])
            lastSent = data
        } catch {}
    }

    private func sendArtwork(_ names: [String]) {
        guard let files else { return }
        let session = WCSession.default
        let inFlight = Set(session.outstandingFileTransfers.compactMap { $0.file.metadata?["name"] as? String })
        for name in Set(names) where files.hasArtwork(name) && !inFlight.contains(name) {
            session.transferFile(files.artworkURL(name), metadata: ["name": name])
        }
    }

    /// Carries out a command. The reply says whether it worked; the Watch then shows the next snapshot.
    private func perform(_ command: WatchCommand) -> Bool {
        let actions = IntentActions(model: model)
        let player = model.player
        do {
            switch command {
            case .togglePlayPause: try actions.togglePlayPause()
            case .resume: try actions.resume()
            case .skipBack: actions.skipBack()
            case .skipForward: actions.skipForward()
            case let .playEpisode(key): try actions.play(episodeKey: key)
            case let .playLatest(feedURL): try actions.playLatest(feedURL: feedURL)
            case let .playStation(id): try actions.playStation(id: id)
            case let .seek(seconds): player.seek(to: seconds)
            case let .sendArtwork(names): sendArtwork(names)
            }
            model.snapshots.schedule()
            return true
        } catch {
            return false
        }
    }
}

extension WatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        Task { @MainActor in self.model.snapshots.schedule(); await self.model.snapshots.publishToWatch() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Switching to another Watch: start a session for it.
        session.activate()
        Task { @MainActor in self.lastSent = nil }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.lastSent = nil
            await self.model.snapshots.publishToWatch()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let command = WatchCommand(message: message)
        nonisolated(unsafe) let reply = replyHandler
        Task { @MainActor in
            let ok = command.map(self.perform) ?? false
            reply(["ok": ok])
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let command = WatchCommand(message: message)
        Task { @MainActor in _ = command.map(self.perform) }
    }
}
#endif
