import APIClient
import Common
import Foundation

struct LinkPreviewServiceImpl: LinkPreviewService {
    private let client = APIClient()
    private let cache = LinkPreviewCache()

    struct LinkPreviewRequest: APIRequest {
        typealias Response = LinkPreview

        let url: URL

        var method: HTTPMethod { .get }

        var params: [URLQueryItem] {
            [.init(name: "url", value: url.absoluteString)]
        }

        var resourceName: String {
            "api/communication/link-preview"
        }
    }

    func linkPreview(for url: URL) async -> DataState<LinkPreview> {
        if let cached = await cache.preview(for: url) {
            return .done(response: cached)
        }
        let result = await client.sendRequest(LinkPreviewRequest(url: url))
        switch result {
        case let .success((preview, _)):
            await cache.store(preview, for: url)
            return .done(response: preview)
        case let .failure(error):
            return .failure(error: UserFacingError(error: error))
        }
    }
}

/// The previews that were already loaded in this run of the app.
private actor LinkPreviewCache {
    private var previews = [URL: LinkPreview]()

    func preview(for url: URL) -> LinkPreview? {
        previews[url]
    }

    func store(_ preview: LinkPreview, for url: URL) {
        previews[url] = preview
    }
}
