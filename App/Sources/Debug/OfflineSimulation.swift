#if DEBUG
import Foundation
import PodcastCore

/// Debug builds only: `-AkroasiOffline YES` makes every request fail as if the device had no connection,
/// so the offline states can be tested without touching the Mac's network.
enum OfflineSimulation {
    static var isActive: Bool { UserDefaults.standard.bool(forKey: "AkroasiOffline") }

    static func install() {
        PrivacyHTTPClient.extraProtocolClasses = [NoConnection.self] + PrivacyHTTPClient.extraProtocolClasses
    }

    final class NoConnection: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        }
        override func stopLoading() {}
    }
}
#endif
