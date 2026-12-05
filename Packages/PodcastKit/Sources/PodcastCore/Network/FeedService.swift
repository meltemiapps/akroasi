import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fetches and parses feeds, chapters and transcripts through the privacy client.
public struct FeedService: Sendable {
    public let http: PrivacyHTTPClient
    public init(http: PrivacyHTTPClient) { self.http = http }

    public enum FeedResult: Sendable {
        case unchanged
        case updated(ParsedFeed, PrivacyHTTPClient.Validators, finalURL: URL)
    }

    public func fetchFeed(_ url: URL, validators: PrivacyHTTPClient.Validators? = nil) async throws -> FeedResult {
        switch try await http.fetch(url, validators: validators) {
        case .notModified:
            return .unchanged
        case let .fetched(data, v, finalURL):
            return .updated(try FeedParser.parse(data: data), v, finalURL: finalURL)
        }
    }

    public func fetchChapters(_ url: URL) async throws -> [Chapter] {
        try ChaptersParser.parse(data: try await http.data(from: url))
    }

    /// Picks the best transcript of those offered (timed formats first, preferred language first).
    public func fetchTranscript(from links: [TranscriptLink], preferredLanguage: String? = nil) async throws -> Transcript? {
        let ordered = links.sorted {
            let la = ($0.language?.hasPrefix(preferredLanguage ?? "~") ?? false) ? 0 : 1
            let lb = ($1.language?.hasPrefix(preferredLanguage ?? "~") ?? false) ? 0 : 1
            return (la, $0.syncRank) < (lb, $1.syncRank)
        }
        for link in ordered {
            guard let format = TranscriptFormat(mimeType: link.mimeType) else { continue }
            if let data = try? await http.data(from: link.url),
               let t = try? TranscriptParser.parse(data: data, format: format), !t.cues.isEmpty {
                return t
            }
        }
        return nil
    }
}
