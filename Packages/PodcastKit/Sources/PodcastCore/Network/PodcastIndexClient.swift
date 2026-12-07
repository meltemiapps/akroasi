import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Optional directory search through the Podcast Index API, using the user's own key and secret
/// or their own proxy, or else the app key built in from the git-ignored Config/Local.xcconfig.
public struct PodcastIndexClient: Sendable {
    public struct Credentials: Sendable, Equatable, Codable {
        public var apiKey: String
        public var apiSecret: String
        /// Default https://api.podcastindex.org/api/1.0 ; a self-hosted proxy can be used instead.
        public var baseURL: URL
        public init(apiKey: String, apiSecret: String, baseURL: URL = URL(string: "https://api.podcastindex.org/api/1.0")!) {
            self.apiKey = apiKey; self.apiSecret = apiSecret; self.baseURL = baseURL
        }
    }

    public struct SearchResult: Sendable, Equatable, Identifiable, Decodable {
        public var id: Int
        public var title: String
        public var author: String?
        public var url: URL
        public var image: String?
        public var description: String?
    }

    private struct Response: Decodable { var feeds: [SearchResult] }

    public let credentials: Credentials
    public let http: PrivacyHTTPClient

    public init(credentials: Credentials, http: PrivacyHTTPClient) {
        self.credentials = credentials; self.http = http
    }

    public func search(_ term: String) async throws -> [SearchResult] {
        var comps = URLComponents(url: credentials.baseURL.appendingPathComponent("search/byterm"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "q", value: term), URLQueryItem(name: "max", value: "30")]
        let data = try await http.data(from: comps.url!, headers: Self.authHeaders(credentials, now: Date()))
        return try JSONDecoder().decode(Response.self, from: data).feeds
    }

    /// Podcast Index auth: SHA-1 of key + secret + unix time.
    public static func authHeaders(_ c: Credentials, now: Date) -> [String: String] {
        let time = String(Int(now.timeIntervalSince1970))
        return [
            "X-Auth-Key": c.apiKey,
            "X-Auth-Date": time,
            "Authorization": sha1Hex(c.apiKey + c.apiSecret + time)
        ]
    }

    static func sha1Hex(_ s: String) -> String {
        #if canImport(CryptoKit)
        return Insecure.SHA1.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
        #else
        return SHA1.hex(Array(s.utf8))
        #endif
    }
}

#if !canImport(CryptoKit)
/// Minimal SHA-1 used only for the Podcast Index auth header on platforms without CryptoKit (Linux tests).
enum SHA1 {
    static func hex(_ message: [UInt8]) -> String {
        var h0: UInt32 = 0x67452301, h1: UInt32 = 0xEFCDAB89, h2: UInt32 = 0x98BADCFE, h3: UInt32 = 0x10325476, h4: UInt32 = 0xC3D2E1F0
        var m = message
        let ml = UInt64(message.count) * 8
        m.append(0x80)
        while m.count % 64 != 56 { m.append(0) }
        for i in (0..<8).reversed() { m.append(UInt8((ml >> (UInt64(i) * 8)) & 0xff)) }
        for chunk in stride(from: 0, to: m.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 80)
            for i in 0..<16 {
                w[i] = (0..<4).reduce(0) { $0 << 8 | UInt32(m[chunk + i * 4 + $1]) }
            }
            for i in 16..<80 { let x = w[i-3] ^ w[i-8] ^ w[i-14] ^ w[i-16]; w[i] = (x << 1) | (x >> 31) }
            var a = h0, b = h1, c = h2, d = h3, e = h4
            for i in 0..<80 {
                let (f, k): (UInt32, UInt32) = i < 20 ? ((b & c) | (~b & d), 0x5A827999)
                    : i < 40 ? (b ^ c ^ d, 0x6ED9EBA1)
                    : i < 60 ? ((b & c) | (b & d) | (c & d), 0x8F1BBCDC)
                    : (b ^ c ^ d, 0xCA62C1D6)
                let t = ((a << 5) | (a >> 27)) &+ f &+ e &+ k &+ w[i]
                e = d; d = c; c = (b << 30) | (b >> 2); b = a; a = t
            }
            h0 &+= a; h1 &+= b; h2 &+= c; h3 &+= d; h4 &+= e
        }
        return [h0, h1, h2, h3, h4].map { String(format: "%08x", $0) }.joined()
    }
}
#endif
