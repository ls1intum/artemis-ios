# Networking and services

All server communication goes through one stack so that authentication, logging, retries, date decoding and error mapping behave the same everywhere.

## The two ways to call the server

1. **The generated OpenAPI client.** Operations from `openapi.yaml` of the core modules, used with `APIClient().call { client in ... }`. It returns a `DataState<T>`.
2. **A hand-written `APIRequest`.** A small struct that describes one endpoint, sent with `APIClient.sendRequest(_:)`. It returns `Result<(Response, Int), APIClientError>`.

Use the generated operation when the endpoint exists in the OpenAPI definition. Use an `APIRequest` otherwise. If an endpoint is missing or its definition is wrong, fix the definition in the core modules (`ARCH-4`).

## Service pattern

```swift
// LectureService.swift
protocol LectureService {
    func getLectureDetails(lectureId: Int) async -> DataState<Lecture>
}

enum LectureServiceFactory {
    static let shared: LectureService = LectureServiceImpl()
}

// LectureServiceImpl.swift
struct LectureServiceImpl: LectureService {
    private let client = APIClient()

    struct GetLectureDetailsRequest: APIRequest {
        typealias Response = Lecture
        let lectureId: Int

        var method: HTTPMethod { .get }
        var resourceName: String { "api/lecture/lectures/\(lectureId)/details" }
    }

    func getLectureDetails(lectureId: Int) async -> DataState<Lecture> {
        switch await client.sendRequest(GetLectureDetailsRequest(lectureId: lectureId)) {
        case .success((let response, _)):
            return .done(response: response)
        case .failure(let error):
            return .failure(error: UserFacingError(error: error))
        }
    }
}
```

View models take the service as an initializer parameter with the factory as the default value, so tests can pass a fixture:

```swift
init(courseService: CourseService = CourseServiceFactory.shared) { ... }
```

## Rules

**NET-1 `APIClient` is the only way to the Artemis server.** All HTTP requests to the server MUST use the generated OpenAPI client or `APIClient.sendRequest`. You MUST NOT create a `URLSession`, a `URLSessionConfiguration`, a `URLRequest` for the server, or a custom transport. Do not add a networking library. Do not attach tokens or cookies yourself.

*Exception:* Lecture media (`LectureMediaDownloader` and `LectureMediaProxy` in `CourseView/LectureTab`) is fetched with its own ephemeral `URLSession`, and it attaches the session token itself. This is deliberate. `APIClient` installs the token as a domain-wide cookie, and AVFoundation adds cookies from its own store even when it is given none, so a media URL that redirects to another host could receive the token. The private session has no cookie or credential storage, sends the token only to the Artemis origin, and drops it on a redirect to another origin (`LectureMediaRequestPolicy`). Everything else, including binary downloads (`DataResponse` of `APIClient`), goes through `APIClient`.

*Legacy:* `AppDelegate` reads the cookie storage of `URLSession.shared`. It is not a precedent. If you believe that a new case needs its own `URLSession`, say why in the pull request and ask for approval before you write the code. Prefer extending `APIClient` in the core modules.

**NET-2 Services have the standard shape.** Every group of related endpoints is a service:
- a `protocol <Name>Service` in `<Name>Service.swift`,
- an implementation `<Name>ServiceImpl` in its own file, normally a `struct`,
- an `enum <Name>ServiceFactory { static let shared: <Name>Service }`,
- all under `Services/<Name>Service/` of the feature module.

Services MUST NOT hold UI state. They MUST NOT import `SwiftUI`. View models MUST receive the service through their initializer (default `<Name>ServiceFactory.shared`). Do not use a service as a global from inside a view or a model.

**NET-3 One request type per endpoint.** Hand-written requests are nested structs in the service implementation, with `typealias Response`, `method`, `resourceName` and, where needed, `params` and `body`. Use `RawResponse` when the response has no body that you read. Do not build URLs by string concatenation outside `resourceName`. Pass query values through `params`, which encodes them.

**NET-4 Return `DataState` or `NetworkResponse`, and never leak `APIClientError`.**
- Reads return `DataState<T>`. Writes without a result return `NetworkResponse`. Map failures with `UserFacingError(error:)`.
- A service MAY throw a module-specific error type instead when callers must branch on the kind of failure, for example a missing permission against a missing result. That type MUST be `Equatable`, MUST be mapped from `APIClientError` inside the service, and MUST keep the HTTP status. Never collapse a 401 or 403 into a generic failure.
- Callers MUST NOT show raw error descriptions to users. User-facing text comes from `UserFacingError` or from a String Catalog symbol (`L10N-2`).

**NET-5 Models are `Codable` DTOs.** Decode into types from `SharedModels` or into a module-local DTO. Do not parse JSON with `JSONSerialization` into dictionaries to read fields. Do not configure your own `JSONDecoder` date strategy, because `APIClient` decodes dates with `.customISO8601`. Fields that the server can omit MUST be optional. Force unwrapping a decoded field is not allowed.

**NET-6 Authentication is not your job.** `APIClient` sends the session token and logs the user out when it expires. Code outside the core modules MUST NOT read, store, compare or print tokens or cookies. Do not log request or response bodies that can contain personal data.

**NET-7 Handle cancellation and stale results.** Start loads from `.task` or `.task(id:)` so that they are cancelled with the view. After every `await`, make sure that the result still belongs to the current screen, course, account and selection before you store it. A response for something the user has already left MUST NOT overwrite newer state. Test this (`TEST-4`).

**NET-8 Treat server-provided links as untrusted.** A link or path from the server MUST be resolved against the signed-in server's base URL before you fetch or open it. Accept only the same scheme, host and port, and reject embedded credentials. Open links to other hosts in the system browser. Never send the session token to another host.

**NET-9 Make a failed request recoverable.** Every user-initiated or screen-load request that can fail MUST offer a retry or a clear message through `DataStateView` or an equivalent state (`UI-8`). An uncertain write, where the server may have accepted the request, MUST NOT be repeated silently. Ask the user.
