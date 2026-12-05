import Foundation

/// One chapter from a `podcast:chapters` JSON file (application/json+chapters).
public struct Chapter: Sendable, Equatable, Codable, Hashable, Identifiable {
    public var id: TimeInterval { start }
    public var start: TimeInterval
    public var end: TimeInterval?
    public var title: String
    public var imageURL: URL?
    public var url: URL?
    /// `toc: false` chapters are silent markers (e.g. artwork changes) and are hidden from lists.
    public var isInTableOfContents: Bool

    public init(start: TimeInterval, end: TimeInterval? = nil, title: String, imageURL: URL? = nil, url: URL? = nil, isInTableOfContents: Bool = true) {
        self.start = start; self.end = end; self.title = title
        self.imageURL = imageURL; self.url = url; self.isInTableOfContents = isInTableOfContents
    }
}

public enum ChaptersParser {
    private struct File: Decodable {
        struct Item: Decodable {
            var startTime: Double
            var endTime: Double?
            var title: String?
            var img: String?
            var url: String?
            var toc: Bool?
        }
        var chapters: [Item]
    }

    public static func parse(data: Data) throws -> [Chapter] {
        let file = try JSONDecoder().decode(File.self, from: data)
        let sorted = file.chapters.sorted { $0.startTime < $1.startTime }
        return sorted.map {
            Chapter(start: max(0, $0.startTime), end: $0.endTime, title: $0.title ?? "",
                    imageURL: $0.img.flatMap(URL.init(string:)), url: $0.url.flatMap(URL.init(string:)),
                    isInTableOfContents: $0.toc ?? true)
        }
    }
}

public extension Array where Element == Chapter {
    /// Index of the chapter playing at `time`, or nil before the first chapter. O(log n).
    func index(at time: TimeInterval) -> Int? {
        guard let first, time >= first.start else { return nil }
        var lo = 0, hi = count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if self[mid].start <= time { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// The artwork that should show at `time`: the latest chapter at or before it that has an image.
    func imageURL(at time: TimeInterval) -> URL? {
        guard let i = index(at: time) else { return nil }
        return self[...i].last(where: { $0.imageURL != nil })?.imageURL
    }

    /// Chapters to list, without `toc: false` markers.
    var tableOfContents: [Chapter] { filter(\.isInTableOfContents) }
}
