import SwiftUI
import PodcastCore
#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#else
import AppKit
typealias PlatformImage = NSImage
#endif

/// Artwork is fetched once through the privacy client (no cookies, generic User-Agent) and cached on disk.
actor ArtworkCache {
    static let shared = ArtworkCache()
    private let memory = NSCache<NSURL, PlatformImage>()
    private let directory: URL
    private var inFlight: [URL: Task<PlatformImage?, Never>] = [:]
    private let http = PrivacyHTTPClient()

    init() {
        directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        memory.countLimit = 300
    }

    func image(for url: URL) async -> PlatformImage? {
        if let m = memory.object(forKey: url as NSURL) { return m }
        if let t = inFlight[url] { return await t.value }
        let file = directory.appendingPathComponent(Self.fileName(url))
        let http = self.http
        let task = Task<PlatformImage?, Never> {
            if let data = try? Data(contentsOf: file), let img = PlatformImage(data: data) { return img }
            guard let data = try? await http.data(from: url), let img = PlatformImage(data: data) else { return nil }
            try? data.write(to: file, options: .atomic)
            return img
        }
        inFlight[url] = task
        let img = await task.value
        inFlight[url] = nil
        if let img { memory.setObject(img, forKey: url as NSURL) }
        return img
    }

    /// Artwork already on disk, without any network request (CarPlay: never a fresh fetch per row).
    nonisolated func cachedImage(for url: URL) -> PlatformImage? {
        let file = directory.appendingPathComponent(Self.fileName(url))
        return (try? Data(contentsOf: file)).flatMap { PlatformImage(data: $0) }
    }

    private static func fileName(_ url: URL) -> String {
        let h = url.absoluteString.unicodeScalars.reduce(into: UInt64(1469598103934665603)) { $0 = ($0 ^ UInt64($1.value)) &* 1099511628211 }
        return String(format: "%016llx", h)
    }
}

struct ArtworkView: View {
    var url: URL?
    var title: String
    var size: CGFloat
    var cornerRadius: CGFloat? = nil
    @State private var image: PlatformImage?

    var body: some View {
        let radius = cornerRadius ?? size * 0.2
        ZStack {
            if let image {
                #if canImport(UIKit)
                Image(uiImage: image).resizable().scaledToFill()
                #else
                Image(nsImage: image).resizable().scaledToFill()
                #endif
            } else {
                placeholderColor(for: title)
                Text(initials).font(.system(size: size * 0.3, weight: .heavy)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url else { image = nil; return }
            image = await ArtworkCache.shared.image(for: url)
        }
    }

    private var initials: String {
        let words = title.split(separator: " ").filter { $0.first?.isLetter == true }
        return String(words.prefix(2).compactMap(\.first)).uppercased()
    }
}
