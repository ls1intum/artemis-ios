import APIClient
import Foundation
import Synchronization

/// Answers every request of the shared URL session without a network and records it, so that a test sees whether
/// `APIClient` sent a request at all. Register it only for the duration of a test.
final class RecordingURLProtocol: URLProtocol {
    private static let recorded = Mutex<[URL]>([])

    static var requests: [URL] {
        recorded.withLock { $0 }
    }

    static func reset() {
        recorded.withLock { $0 = [] }
    }

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let url = request.url ?? URL(fileURLWithPath: "/")
        Self.recorded.withLock { $0.append(url) }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        if let response {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// A request that `APIClient` sends like any other, to see which login session the work of a task is bound to.
struct SessionProbeRequest: APIRequest {
    typealias Response = RawResponse

    var method: HTTPMethod {
        .get
    }

    var resourceName: String {
        "api/session-probe"
    }
}
