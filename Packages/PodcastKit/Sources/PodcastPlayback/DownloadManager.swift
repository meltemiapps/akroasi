#if !os(tvOS) // Apple TV streams only: no downloads, and no space to keep them.
import Foundation
import Observation
import PodcastCore
import PodcastStore

/// Episode downloads on a background URLSession, so they continue when the app is suspended.
/// Files live in Application Support/Downloads, excluded from device backups.
@MainActor
@Observable
public final class DownloadManager: NSObject {
    nonisolated public static let sessionIdentifier = "downloads.background"

    public private(set) var progress: [String: Double] = [:]
    public var backgroundCompletionHandler: (() -> Void)?

    /// Keys of episodes whose downloads finish; the app applies them to the store.
    public var onFinished: ((_ episodeKey: String, _ fileName: String?) -> Void)?

    private var session: URLSession!
    private let directory: URL

    public override init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var dir = directory
        try? dir.setResourceValues(values)
        super.init()
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.httpAdditionalHeaders = ["User-Agent": PrivacyHTTPClient.genericAgent]
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }

    public func localURL(for episode: Episode) -> URL? {
        guard episode.downloadState == .downloaded, let name = episode.localFileName else { return nil }
        let url = directory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func download(_ episode: Episode) {
        guard let url = episode.enclosureURL, episode.downloadState != .downloading else { return }
        let task = session.downloadTask(with: url)
        task.taskDescription = episode.key
        episode.downloadState = .downloading
        progress[episode.key] = 0
        task.resume()
    }

    public func cancel(_ episode: Episode) {
        let key = episode.key // don't capture the SwiftData model in a @Sendable closure
        session.getAllTasks { tasks in
            tasks.filter { $0.taskDescription == key }.forEach { $0.cancel() }
        }
        episode.downloadState = .none
        progress[episode.key] = nil
    }

    public func remove(_ episode: Episode) {
        if let name = episode.localFileName {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
        episode.localFileName = nil
        episode.downloadState = .none
    }

    /// Bytes used by downloaded episodes.
    public func usedBytes() -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    nonisolated static func fileName(for key: String, remote: URL?) -> String {
        let ext = remote?.pathExtension.isEmpty == false ? remote!.pathExtension : "mp3"
        let safe = key.unicodeScalars.reduce(into: UInt64(1469598103934665603)) { h, c in
            h = (h ^ UInt64(c.value)) &* 1099511628211
        }
        return String(format: "%016llx", safe) + "." + ext
    }
}

extension DownloadManager: URLSessionDownloadDelegate {
    nonisolated public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let key = downloadTask.taskDescription else { return }
        let name = DownloadManager.fileName(for: key, remote: downloadTask.originalRequest?.url)
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dest = base.appendingPathComponent("Downloads", isDirectory: true).appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dest)
        let moved = (try? FileManager.default.moveItem(at: location, to: dest)) != nil
        MainActor.assumeIsolated {
            progress[key] = nil
            onFinished?(key, moved ? name : nil)
        }
    }

    nonisolated public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                                       totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let key = downloadTask.taskDescription, totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        MainActor.assumeIsolated { progress[key] = fraction }
    }

    nonisolated public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let key = task.taskDescription, (error as NSError).code != NSURLErrorCancelled else { return }
        MainActor.assumeIsolated {
            progress[key] = nil
            onFinished?(key, nil)
        }
    }

    nonisolated public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            backgroundCompletionHandler?()
            backgroundCompletionHandler = nil
        }
    }
}
#endif
