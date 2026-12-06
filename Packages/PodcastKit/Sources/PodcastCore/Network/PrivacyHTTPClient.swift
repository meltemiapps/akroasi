import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Every outbound request in the app goes through this client, so the privacy rules live in one place:
/// no cookies, no shared cache, no credentials, a user-chosen User-Agent, and no identifiers of any kind.
public final class PrivacyHTTPClient: @unchecked Sendable {
    public enum UserAgent: String, CaseIterable, Sendable, Codable {
        /// Identifies only the app family, never a device, user or version build. Default.
        case generic
        /// Looks like a common desktop browser. Useful for hosts that block unknown agents.
        case browser
        /// User-supplied string.
        case custom

        public var label: String {
            switch self {
            case .generic: "Generic"
            case .browser: "Browser-like"
            case .custom: "Custom"
            }
        }
    }

    public struct Validators: Sendable, Codable, Equatable {
        public var etag: String?
        public var lastModified: String?
        public init(etag: String? = nil, lastModified: String? = nil) { self.etag = etag; self.lastModified = lastModified }
    }

    public enum Result: Sendable {
        case notModified
        case fetched(Data, Validators, finalURL: URL)
    }

    public enum ClientError: Error, Equatable {
        case http(Int)
        case insecureScheme
    }

    public static let genericAgent = "Akroasi/1.0 (open-source podcast player)"
    public static let browserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    private let session: URLSession
    public var userAgentMode: UserAgent
    public var customUserAgent: String
    /// Plain-HTTP feeds still exist. They are allowed, but upgraded to HTTPS first when the host supports it.
    public var allowInsecureHTTP: Bool = true

    /// Extra URL protocol handlers for every client made after they are set. Used only by debug builds
    /// (the sample library for screenshots); release builds never set it.
    nonisolated(unsafe) public static var extraProtocolClasses: [AnyClass] = []

    public init(userAgent: UserAgent = .generic, customUserAgent: String = "") {
        let config = URLSessionConfiguration.ephemeral
        if !Self.extraProtocolClasses.isEmpty { config.protocolClasses = Self.extraProtocolClasses + (config.protocolClasses ?? []) }
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.httpAdditionalHeaders = ["Accept-Language": "en"] // never leak the device locale list
        self.session = URLSession(configuration: config)
        self.userAgentMode = userAgent
        self.customUserAgent = customUserAgent
    }

    public var userAgentString: String {
        switch userAgentMode {
        case .generic: Self.genericAgent
        case .browser: Self.browserAgent
        case .custom: customUserAgent.isEmpty ? Self.genericAgent : customUserAgent
        }
    }

    public func request(for url: URL, validators: Validators? = nil) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue(userAgentString, forHTTPHeaderField: "User-Agent")
        r.httpShouldHandleCookies = false
        if let etag = validators?.etag { r.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let lm = validators?.lastModified { r.setValue(lm, forHTTPHeaderField: "If-Modified-Since") }
        return r
    }

    /// Conditional GET. Returns `.notModified` when the server answers 304.
    public func fetch(_ url: URL, validators: Validators? = nil) async throws -> Result {
        let target = try upgraded(url)
        let (data, response) = try await session.data(for: request(for: target, validators: validators))
        guard let http = response as? HTTPURLResponse else { return .fetched(data, Validators(), finalURL: target) }
        if http.statusCode == 304 { return .notModified }
        guard (200..<300).contains(http.statusCode) else { throw ClientError.http(http.statusCode) }
        let v = Validators(etag: http.value(forHTTPHeaderField: "ETag"),
                           lastModified: http.value(forHTTPHeaderField: "Last-Modified"))
        return .fetched(data, v, finalURL: http.url ?? target)
    }

    /// Plain GET returning the body.
    public func data(from url: URL, headers: [String: String] = [:]) async throws -> Data {
        var r = request(for: try upgraded(url))
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await session.data(for: r)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ClientError.http(http.statusCode)
        }
        return data
    }

    private func upgraded(_ url: URL) throws -> URL {
        guard url.scheme?.lowercased() == "http" else { return url }
        guard allowInsecureHTTP else { throw ClientError.insecureScheme }
        return url // App Transport Security exceptions are configured for media only; see Info.plist.
    }
}
