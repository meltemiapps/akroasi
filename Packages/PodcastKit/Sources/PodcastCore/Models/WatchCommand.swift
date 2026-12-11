import Foundation

/// What the Apple Watch asks the iPhone to do. The Watch is a remote: the iPhone plays; the Watch sends one of
/// these over WatchConnectivity (device to device) and shows the snapshot the iPhone sends back.
public enum WatchCommand: Codable, Equatable, Sendable {
    case togglePlayPause
    case resume
    case skipBack
    case skipForward
    case playEpisode(key: String)
    case playLatest(feedURL: String)
    case playStation(id: String)
    case seek(to: Double)
    /// Ask for artwork thumbnails the Watch does not have yet (file names from the snapshot).
    case sendArtwork(names: [String])

    /// The WatchConnectivity message key.
    public static let messageKey = "command"
    /// The application-context key the iPhone sends the snapshot under.
    public static let snapshotKey = "snapshot"

    /// As a WatchConnectivity message (property-list types only).
    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.messageKey: data]
    }

    public init?(message: [String: Any]) {
        guard let data = message[Self.messageKey] as? Data,
              let command = try? JSONDecoder().decode(WatchCommand.self, from: data) else { return nil }
        self = command
    }
}
