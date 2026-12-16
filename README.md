# Artemis iOS

The native iPhone and iPad app of [Artemis](https://github.com/ls1intum/Artemis), the interactive learning platform of the Technical University of Munich. Students use it to follow their courses, work on exercises, watch lectures, talk to tutors and fellow students, and ask the virtual tutor Iris.

| | |
| --- | --- |
| **Artemis server and webapp** | [ls1intum/Artemis](https://github.com/ls1intum/Artemis) |
| **Android app** | [ls1intum/artemis-android](https://github.com/ls1intum/artemis-android) |
| **Shared Swift code** | [ls1intum/artemis-ios-core-modules](https://github.com/ls1intum/artemis-ios-core-modules) |
| **Official documentation** | [docs.artemis.tum.de](https://docs.artemis.tum.de) |

The app is SwiftUI only, targets **iOS 26** and builds with **Xcode 27** (Swift 6.4.3 toolchain, Swift 6 language mode, see [Swift style](docs/development/swift-style.md)).

## Subsystem decomposition

The Artemis platform consists of one server and three client applications. The server owns all data and business logic and offers two interfaces, a REST API and a WebSocket (STOMP) connection for live updates. The webapp, the iOS app and the Android app are independent components that use these interfaces, so a message sent from one client reaches the others within moments.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryBorderColor': '#24292f', 'primaryTextColor': '#24292f', 'lineColor': '#24292f', 'clusterBkg': '#ffffff', 'clusterBorder': '#24292f', 'edgeLabelBackground': '#ffffff', 'fontSize': '14px'}}}%%
flowchart TB
    web["«component»<br/><b>Webapp</b><br/>Angular"]
    ios["«component»<br/><b>iOS app</b><br/>Swift, SwiftUI<br/>(this repository)"]
    android["«component»<br/><b>Android app</b><br/>Kotlin"]

    api(("REST API<br/>WebSocket<br/>(STOMP)"))

    server["«component»<br/><b>Artemis server</b><br/>Spring Boot"]

    db["«component»<br/><b>Database</b>"]
    vcs["«component»<br/><b>Code repositories<br/>and build agents</b>"]
    iris["«component»<br/><b>Iris</b><br/>virtual tutor"]
    relay["«component»<br/><b>Push notification<br/>relay</b>"]
    pns["«external system»<br/><b>Apple and Google<br/>push services</b>"]

    web -.->|"«use»"| api
    ios -.->|"«use»"| api
    android -.->|"«use»"| api
    api --- server
    server -.->|"«use»"| db
    server -.->|"«use»"| vcs
    server -.->|"«use»"| iris
    server -.->|"«use»"| relay
    relay -.->|"«use»"| pns
```

The circle is the interface that the server provides. A dashed arrow marked «use» is a dependency of the component at its tail on the one at its head.

| Component | Responsibility | Where |
| --- | --- | --- |
| Artemis server | Single source of truth: authentication, course content, grading, messaging, notifications | [Artemis](https://github.com/ls1intum/Artemis) |
| Webapp | Reference client with the full feature set, including instructor and administration tools | [Artemis](https://github.com/ls1intum/Artemis) (`src/main/webapp`) |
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
| Calendar | Home screen widget with the upcoming events of a course (there is no calendar screen in the app) | `Calendar`, `ArtemisWidgetExtension` |
| Notifications | In-app notification center, push notifications with reply, mute and save actions, notification settings | `Notifications`, `ArtemisNotificationExtension` |
| Links | Artemis links open the matching screen in the app (see `Navigation`) | `Navigation` |

On the login screen a user picks an Artemis instance (TUM, KIT, Codeability, Hochschule München or a custom URL) and signs in with username and password, SAML2, OIDC or a passkey, depending on what the server offers.

### Feature scope compared with the webapp and the Android app

The three clients do not offer the same features. The webapp is the most complete. The mobile apps focus on what students need on the go, and each of them covers a different subset. When you plan a feature or answer a user who misses one, check this table first, then the other clients and the server. The Artemis documentation describes the platform features.

The table compares this app (`develop`, version 3.2.1) with the [Android app](https://github.com/ls1intum/artemis-android) (3.2.1, released on 2026-12-06). It was checked against the source of both apps on 2026-12-14. ✓ means the app has a screen for it, — means it has none. The [Mobile Applications page](https://docs.artemis.tum.de/student/getting-started/mobile-applications) of the Artemis documentation has a more detailed table for users.

| Area | Feature | iOS | Android |
| --- | --- | :---: | :---: |
| Login and account | Username and password, SAML2, OIDC and passkey login | ✓ | ✓ |
| | Manage passkeys | ✓ | ✓ |
| | Create an Artemis account in the app | — | ✓ |
| | Change the profile picture | ✓ | ✓ |
| | Choose the AI experience (cloud, local or none) | ✓ | — |
| | Settings screen with privacy policy, imprint, licenses, build information and bug report | ✓ | ✓ |
| | Prompt to update when the server requires a newer app | ✓ | ✓ |
| Courses | Course list, registration for new courses | ✓ | ✓ |
| Exercises | List and search exercises, problem statement, results and feedback review | ✓ | ✓ |
| | Answer text exercises, with drafts | ✓ | ✓ |
| | Live quizzes and quiz practice (multiple choice, drag and drop, short answer) | ✓ | ✓ |
| | Quiz training with leaderboard | ✓ | ✓ |
| | Take part in programming, modeling and file upload exercises | — | — |
| Lectures | Lectures and their units, slide PDFs, video playback, attachments | ✓ | ✓ |
| Communication | Channels, group chats and direct messages with threads, reactions, edits, forwarding and saved messages | ✓ | ✓ |
| | Rich text composer with attachments, drafts and mentions of people, channels, exercises, lectures and FAQs | ✓ | ✓ |
| | Browse, create, archive and delete channels, add and remove members, edit channel details | ✓ | ✓ |
| | Leave a channel (Android: leave group chats only) | ✓ | — |
| | Search the member list of a conversation | ✓ | ✓ |
| | Mark all conversations of a course as read | ✓ | ✓ |
| | Preview card for external web links in messages | ✓ | ✓ |
| | Grant and revoke the moderator role of a channel member | ✓ | ✓ |
| | Profile sheet of a user with a shortcut to message them, code of conduct | ✓ | ✓ |
| | Write messages without a connection and send them later | ✓ | ✓ |
| FAQ | Read course FAQs | ✓ | ✓ |
| | Propose a FAQ | ✓ | — |
| Search | One search for messages, channels, lectures, exercises and FAQs of a course | ✓ | — |
| | Search messages within one conversation | ✓ | ✓ |
| Iris | Chat with the virtual tutor | ✓ | — |
| Calendar | Home screen widget with upcoming course events (Android: planned, [#477](https://github.com/ls1intum/artemis-android/issues/477)) | ✓ | — |
| | Calendar screen in the app | — | — |
| Notifications | Push notifications with reply and mute actions | ✓ | ✓ |
| | Push notification action to save the message | ✓ | — |
| | Push notification action to mark the conversation as read | ✓ | ✓ |
| | In-app notification center | ✓ | — |
| | Notification settings of a course | ✓ | ✓ |
| Links | Artemis links open the matching screen | ✓ | ✓ |
| Devices | Layout for the large screen of a tablet | ✓ | ✓ |

Neither app offers these, so they are only in the webapp:

- Taking part in programming, modeling and file upload exercises. The apps show the problem statement and the results.
- Exam mode and exam participation. Exam channels appear as a section of the conversation list in both apps.
- A calendar screen, competencies, learning paths and tutorial groups.
- Instructor and administration tools such as course management, grading and assessment.

Keep the table current. When you add a feature here, change its row in the same pull request. When you suspect that the Android app has moved on, compare again: list the feature modules in `feature/` of the Android repository and search its source for the feature, because its README does not list features. Then update the date and the versions above.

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
| `ArtemisUITests/` | UI tests that take the App Store screenshots |
| `scripts/`, `.github/workflows/` | Build, test, lint and release automation, as shell scripts around `xcodebuild` |
| `tools/model-review/` | Source of the bundled offline model review viewer (a web bundle used by the result screens) |
| `docs/` | Documentation |

Shared code lives in the separate package [`artemis-ios-core-modules`](https://github.com/ls1intum/artemis-ios-core-modules): networking (`APIClient` with the generated OpenAPI client and the STOMP websocket client), shared models, login and account, push notification handling, markdown rendering and the design library. Look there before you add a utility, a view or a model. The app takes it as a Swift package, and a change to it is released there first, then the pin in `ArtemisKit/Package.swift` and `Package.resolved` is raised here.

## Module decomposition of the iOS app

Each feature is a module of the `ArtemisKit` package. Arrows show what a module depends on. Every module also uses `Extensions` (small shared helpers) and the core modules, which the diagram leaves out. `ArtemisKit` is the umbrella module that the app target imports. It contains the root view, the app delegate and the push notification entry points.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryBorderColor': '#24292f', 'primaryTextColor': '#24292f', 'lineColor': '#24292f', 'clusterBkg': '#ffffff', 'clusterBorder': '#24292f', 'edgeLabelBackground': '#ffffff', 'fontSize': '14px'}}}%%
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

Lint, the test run and a warnings check run in CI for every push (`build-and-test-ios-app`). CI fails on compiler and tool warnings. A pull request to `develop` must also bump `APP_VERSION_NUMBER`, which `check-version-bump` verifies, and it must not duplicate a pull request to `main`. The checks under `scripts/tests/` cover the scripts of the pipeline and run with `for test in scripts/tests/*_test.sh; do bash "$test"; done`. `scripts/test.sh` runs the tests on a new simulator, as CI does.

Releases go to TestFlight: `scripts/archive.sh` builds and exports the IPA, and `scripts/upload-testflight.sh` uploads it (the `release-ios-app` workflow runs both on every push to `develop`). Xcode signs with an App Store Connect API key (the three `IOS_APP_STORE_CONNECT_API_KEY_*` secrets), so the machine needs Xcode and no other tool. Xcode does not sign the archive (it would make a new development certificate on every run and fail on the second one), so `scripts/embed-entitlements.sh` signs its bundles ad hoc with the entitlements of the project and the export keeps them; without them the app gets no push token. `scripts/check-ipa-entitlements.sh` compares the exported IPA with the `.entitlements` files of the project and fails the build if one is missing. The key needs the Admin role, because Apple lets only Admins use cloud-managed distribution certificates; a key with a lower role fails in the export with "Cloud signing permission error". The App Store screenshots come from `scripts/screenshots.sh` (see [Testing](docs/development/testing.md#app-store-screenshots)); the `take-screenshots` workflow runs it on demand.

## Contributing

Read [`docs/development/`](docs/development/README.md) before your first change. It holds the binding rules with IDs (`ARCH-`, `NET-`, `SWIFT-`, `UI-`, `L10N-`, `TEST-`, `PR-`) and a review checklist. [`AGENTS.md`](AGENTS.md) is a one-page summary of them, and `CLAUDE.md` imports it for Claude Code.

The short version: branch from `develop`, keep one concern per pull request, title it `` `Area`: Imperative summary ``, add a test that fails without your change, and run lint and the full test suite before you push.

## More documentation

- [Artemis documentation](https://docs.artemis.tum.de): the platform, its concepts and how to operate a server
- [Artemis server and webapp](https://github.com/ls1intum/Artemis) and [Artemis Android](https://github.com/ls1intum/artemis-android): the other parts of the system
- [Developer guidelines](docs/development/README.md): the binding rules of this repository
- [Message composer](docs/message-composer.md): how the rich text composer behaves
- [Core modules](https://github.com/ls1intum/artemis-ios-core-modules): shared networking, models and design library
