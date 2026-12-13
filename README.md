# Artemis iOS

The native iPhone and iPad app of [Artemis](https://github.com/ls1intum/Artemis), the interactive learning platform of the Technical University of Munich. Students use it to follow their courses, work on exercises, watch lectures, talk to tutors and fellow students, and ask the virtual tutor Iris.

| | |
| --- | --- |
| **Artemis server and webapp** | [ls1intum/Artemis](https://github.com/ls1intum/Artemis) |
| **Android app** | [ls1intum/artemis-android](https://github.com/ls1intum/artemis-android) |
| **Shared Swift code** | [ls1intum/artemis-ios-core-modules](https://github.com/ls1intum/artemis-ios-core-modules) |
| **Official documentation** | [docs.artemis.tum.de](https://docs.artemis.tum.de) |

The app is SwiftUI only, targets **iOS 26** and builds with **Xcode 27** (Swift 6.4 toolchain, Swift 5 language mode, see [Swift style](docs/development/swift-style.md)).

## Where this app fits

Artemis is one server with three clients. The server owns all data and logic. The webapp, the iOS app and the Android app are different front ends for the same REST API and the same live WebSocket connection, so a message sent on one client shows up on the others within moments.

```mermaid
flowchart LR
    subgraph clients["Clients"]
        direction TB
        web["<b>Webapp</b><br/>Angular, part of the Artemis repository<br/>students, tutors, instructors, admins"]
        ios["<b>iOS app</b><br/>this repository<br/>SwiftUI, students"]
        android["<b>Android app</b><br/>artemis-android<br/>Kotlin, students"]
    end

    subgraph server["Artemis server (Spring Boot)"]
        direction TB
        rest["REST API"]
        ws["WebSocket (STOMP)<br/>live messages and updates"]
        domain["Courses, exercises, lectures,<br/>communication, FAQ, notifications"]
        rest --- domain
        ws --- domain
    end

    db[("Database")]
    ext["Connected services<br/>code repositories and builds,<br/>Iris (virtual tutor)"]
    push["Push notification relay<br/>and Apple / Google push services"]

    web -->|"REST + WebSocket"| server
    ios -->|"REST + WebSocket"| server
    android -->|"REST + WebSocket"| server
    server --> db
    server --> ext
    server -.->|"push notifications"| push
    push -.-> ios
    push -.-> android
```

| Component | Role | Where |
| --- | --- | --- |
| Artemis server | Single source of truth. Authentication, course content, grading, messaging, notifications | [Artemis](https://github.com/ls1intum/Artemis) |
| Webapp | The reference client with the full feature set, including instructor and administration tools | [Artemis](https://github.com/ls1intum/Artemis) (`src/main/webapp`) |
| iOS app | Native iPhone and iPad client for students | this repository |
| Android app | Native Android client for students | [artemis-android](https://github.com/ls1intum/artemis-android) |

Each university runs its own Artemis server. The app lets the user pick an instance at login, and every request goes to that instance. Server and clients are released independently, so the app has to cope with servers of different versions. Look at [`Notifications`](ArtemisKit/Sources/Notifications) for an example that reads two payload shapes.

For how Artemis itself works, which learning concepts it supports and how to set up a server, read the [official documentation](https://docs.artemis.tum.de). This README covers only the iOS app.

## What the app does

| Area | What a user can do | Module |
| --- | --- | --- |
| Dashboard | See all courses, register for new ones | `Dashboard`, `CourseRegistration` |
| Exercises | List and filter exercises, read the problem statement, see results and feedback, answer **text exercises** (with drafts) and **quizzes** (including quiz training). Other exercise types show their problem statement and results. | `CourseView`, `Quiz` |
| Lectures | Open lectures and their units, read slide PDFs, watch videos with native playback and resume where you stopped, open attachments | `CourseView` |
| Communication | Channels, group chats and direct messages with threads, reactions, edits, forwarding, saved messages, a rich text composer with drafts and attachments | `Messages` |
| Iris | Chat with the virtual tutor from the dashboard, a course, an exercise or a lecture | `Iris` |
| FAQ and search | Read course FAQs, search messages, lectures, exercises and FAQs of a course | `Faq`, `Search` |
| Calendar | Course calendar and a home screen widget | `Calendar`, `ArtemisWidgetExtension` |
| Notifications | In-app notification center, push notifications with reply, mute and save actions, notification settings | `Notifications`, `ArtemisNotificationExtension` |
| Links | Artemis links open the matching screen in the app (see `Navigation`) | `Navigation` |

On the login screen a user picks an Artemis instance (TUM, KIT, Codeability, Hochschule München or a custom URL) and signs in with username and password, SAML2, OIDC or a passkey, depending on what the server offers.

### Feature scope compared with the webapp and the Android app

The three clients do not offer the same features. The webapp is the most complete. The mobile apps focus on what students need on the go, and each of them covers a different subset. When you plan a feature or answer a user who misses one, check what the other clients and the server offer first. The Artemis documentation describes the platform features, and the [Android repository](https://github.com/ls1intum/artemis-android) shows what that app implements.

What this app **does not** offer today, because there is no screen for it:

- Taking part in programming, modeling and file upload exercises (the app shows the problem statement and the results)
- Exam mode and exam participation (exams appear in the calendar and in search only)
- Competencies, learning paths and tutorial groups
- Instructor and administration tools such as course management, grading and assessment

Keep this list current when you add a feature, so that it stays a reliable answer to "does the iOS app do X?".

## Getting started

1. Install Xcode 27 or newer and open `Artemis.xcodeproj`.
2. Select the `Artemis` scheme and an iOS 26 simulator, then run. The first build resolves the Swift packages and runs the R.swift build plugin. Xcode asks you to trust the plugins and macros once. From the command line pass `-skipMacroValidation -skipPackagePluginValidation`.
3. Choose an Artemis instance on the login screen. For a local server pick **custom** and enter its URL. The [Artemis documentation](https://docs.artemis.tum.de) explains how to run a server locally.

Push notifications and the widget need the signing configuration of the team. Everything else runs without it, so use a simulator and `CODE_SIGNING_ALLOWED=NO` for local work.

## Repository layout

| Path | Contents |
| --- | --- |
| `Artemis/` | The app target: entry point and configuration |
| `ArtemisKit/` | Swift package with all app code in feature modules (`Sources/<Module>`) and the tests (`Tests/ArtemisKitTests`) |
| `ArtemisKitTestHost/` | Minimal app host with a real window scene for the tests that need one |
| `ArtemisNotificationExtension/`, `ArtemisWidgetExtension/` | The notification service extension (decrypts push notifications) and the widget |
| `ArtemisUITests/` | UI tests and App Store screenshots |
| `fastlane/`, `scripts/`, `.github/workflows/` | Build, test, lint and release automation |
| `tools/model-review/` | Source of the bundled offline model review viewer (a web bundle used by the result screens) |
| `docs/` | Documentation |

Shared code lives in the separate package [`artemis-ios-core-modules`](https://github.com/ls1intum/artemis-ios-core-modules): networking (`APIClient` with the generated OpenAPI client and the STOMP websocket client), shared models, login and account, push notification handling, markdown rendering and the design library. Look there before you add a utility, a view or a model. The app takes it as a Swift package, and a change to it is released there first, then the pin in `ArtemisKit/Package.swift` and `Package.resolved` is raised here.

## Architecture of the app

Each feature is a module of the `ArtemisKit` package. Arrows show what a module depends on. Every module also uses `Extensions` (small shared helpers) and the core modules, which the diagram leaves out. `ArtemisKit` is the umbrella module that the app target imports. It contains the root view, the app delegate and the push notification entry points.

```mermaid
graph TD
    ArtemisKit --> Dashboard
    ArtemisKit --> CourseRegistration
    ArtemisKit --> CourseView
    ArtemisKit --> Iris
    ArtemisKit --> Messages
    ArtemisKit --> Navigation
    ArtemisKit --> Notifications
    Dashboard --> CourseView
    Dashboard --> CourseRegistration
    CourseView --> Messages
    CourseView --> Iris
    CourseView --> Faq
    CourseView --> Quiz
    CourseView --> Search
    CourseView --> Calendar
    Messages --> Faq
    Dashboard --> Notifications
    CourseView --> Notifications
    Messages --> Notifications
    Iris --> Notifications
    Faq --> Notifications
    Search --> Notifications
    Dashboard --> Navigation
    CourseView --> Navigation
    Messages --> Navigation
    Iris --> Navigation
    Faq --> Navigation
    Search --> Navigation
    Notifications --> Navigation
    Navigation --> Extensions
```

Inside a module the layers are `View → ViewModel → Service protocol → ServiceImpl → APIClient`. View models are `@Observable` and `@MainActor`. Services are injected through a factory, which tests replace with a stub. Screens switch between loading, content and failure through `DataState` and `DataStateView`. Navigation between features goes through the `Navigation` module (`NavigationController`, routes and deep links). [`docs/development/architecture.md`](docs/development/architecture.md) has the rules.

## Development

```sh
# All tests. This is the supported way to run them.
xcodebuild test -project Artemis.xcodeproj -scheme ArtemisKitHostedTests \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -skipMacroValidation -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO

# One test class
#   add  -only-testing:ArtemisKitHostedTests/<ClassName>

# Strict SwiftLint with the version pinned in Package.resolved
scripts/lint.sh
```

The `ArtemisKitHostedTests` scheme runs the tests of the package inside a minimal app host with a real window scene. It starts none of the production services. Some tests need that window scene, so running the package tests alone is not enough.

Lint, the test run and a warnings check run in CI for every push (`build-and-test-ios-app`). CI fails on compiler and tool warnings. A pull request to `develop` must also bump `APP_VERSION_NUMBER`, which `check-version-bump` verifies, and it must not duplicate a pull request to `main`. The checks under `scripts/tests/` cover the helper scripts of the pipeline.

Releases go to TestFlight with fastlane (`fastlane release`, run by the `release-ios-app` workflow). `fastlane screenshots` regenerates the App Store screenshots with the UI tests.

## Contributing

Read [`docs/development/`](docs/development/README.md) before your first change. It holds the binding rules with IDs (`ARCH-`, `NET-`, `SWIFT-`, `UI-`, `L10N-`, `TEST-`, `PR-`) and a review checklist. [`AGENTS.md`](AGENTS.md) is a one-page summary of them, and `CLAUDE.md` imports it for Claude Code.

The short version: branch from `develop`, keep one concern per pull request, title it `` `Area`: Imperative summary ``, add a test that fails without your change, and run lint and the full test suite before you push.

## More documentation

- [Artemis documentation](https://docs.artemis.tum.de): the platform, its concepts and how to operate a server
- [Artemis server and webapp](https://github.com/ls1intum/Artemis) and [Artemis Android](https://github.com/ls1intum/artemis-android): the other parts of the system
- [Developer guidelines](docs/development/README.md): the binding rules of this repository
- [Message composer](docs/message-composer.md): how the rich text composer behaves
- [Core modules](https://github.com/ls1intum/artemis-ios-core-modules): shared networking, models and design library
