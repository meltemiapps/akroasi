import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Optional sync with the user's own gPodder-compatible server (gpodder.net API v2, Nextcloud gPodder Sync, oPodSync).
/// Only subscriptions and play positions are exchanged. The app has no server of its own.
public struct GPodderSyncClient: Sendable {
    public struct Account: Sendable, Equatable, Codable {
        public var server: URL
        public var username: String
        public var deviceID: String
        public init(server: URL, username: String, deviceID: String = "akroasi") {
            self.server = server; self.username = username; self.deviceID = deviceID
        }
    }

    public struct SubscriptionChanges: Sendable, Equatable, Codable {
        public var add: [String]
        public var remove: [String]
        public var timestamp: Int
    }

    public struct EpisodeAction: Sendable, Equatable, Codable {
        public var podcast: String
        public var episode: String
        public var guid: String?
        public var action: String          // "play", "download", "delete", "new"
        public var timestamp: String        // yyyy-MM-dd'T'HH:mm:ss
        public var started: Int?
        public var position: Int?
        public var total: Int?
        public init(podcast: String, episode: String, guid: String?, action: String, timestamp: String, started: Int? = nil, position: Int? = nil, total: Int? = nil) {
            self.podcast = podcast; self.episode = episode; self.guid = guid; self.action = action
            self.timestamp = timestamp; self.started = started; self.position = position; self.total = total
        }
    }

    private struct ActionsResponse: Decodable { var actions: [EpisodeAction]; var timestamp: Int }

    public let account: Account
    public let password: String
    private let session: URLSession

    public init(account: Account, password: String) {
        self.account = account
        self.password = password
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        self.session = URLSession(configuration: config)
    }

    private func url(_ path: String, query: [String: String] = [:]) -> URL {
        var c = URLComponents(url: account.server.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        return c.url!
    }

    private func send(_ url: URL, method: String = "GET", body: Data? = nil) async throws -> Data {
        guard account.server.scheme == "https" else { throw PrivacyHTTPClient.ClientError.insecureScheme }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.httpBody = body
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(PrivacyHTTPClient.genericAgent, forHTTPHeaderField: "User-Agent")
        let token = Data("\(account.username):\(password)".utf8).base64EncodedString()
        r.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: r)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw PrivacyHTTPClient.ClientError.http(http.statusCode)
        }
        return data
    }

    /// Checks the credentials.
    public func login() async throws {
        _ = try await send(url("api/2/auth/\(account.username)/login.json"), method: "POST")
    }

    public func subscriptionChanges(since: Int) async throws -> SubscriptionChanges {
        let data = try await send(url("api/2/subscriptions/\(account.username)/\(account.deviceID).json", query: ["since": String(since)]))
        return try JSONDecoder().decode(SubscriptionChanges.self, from: data)
    }

    public func uploadSubscriptionChanges(add: [String], remove: [String]) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["add": add, "remove": remove])
        _ = try await send(url("api/2/subscriptions/\(account.username)/\(account.deviceID).json"), method: "POST", body: body)
    }

    public func episodeActions(since: Int) async throws -> (actions: [EpisodeAction], timestamp: Int) {
        let data = try await send(url("api/2/episodes/\(account.username).json", query: ["since": String(since)]))
        let r = try JSONDecoder().decode(ActionsResponse.self, from: data)
        return (r.actions, r.timestamp)
    }

    public func uploadEpisodeActions(_ actions: [EpisodeAction]) async throws {
        guard !actions.isEmpty else { return }
        _ = try await send(url("api/2/episodes/\(account.username).json"), method: "POST", body: try JSONEncoder().encode(actions))
    }

    public static func timestamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.string(from: date)
    }
}
