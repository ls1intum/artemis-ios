# Architecture

## Repository layout

| Path | Contents |
| --- | --- |
| `Artemis/` | The app target: entry point, assets, configuration |
| `ArtemisKit/` | Swift package with all app code, split into modules |
| `ArtemisKit/Sources/<Module>/` | One module: `ArtemisKit` (umbrella), `Calendar`, `CourseRegistration`, `CourseView`, `Dashboard`, `Extensions`, `Faq`, `Iris`, `Messages`, `Navigation`, `Notifications`, `Quiz`, `Search` |
| `ArtemisKit/Tests/ArtemisKitTests/` | Unit and hosted integration tests of all modules |
| `ArtemisKitTestHost/` | Minimal app host with a real window scene for scene-dependent tests |
| `ArtemisNotificationExtension/`, `ArtemisWidgetExtension/` | App extensions |
| `ArtemisUITests/` | UI tests and screenshots |
| `fastlane/`, `scripts/` | Build, test, lint and release automation |
| `docs/` | Documentation, including these guidelines |

A feature module follows this shape. Create only the folders that you need.

```
Sources/<Module>/
├── Models/              module-local models (shared models belong in SharedModels, see ARCH-4)
├── Services/<Name>Service/
│   ├── <Name>Service.swift       protocol and factory
│   └── <Name>ServiceImpl.swift   APIClient implementation
├── ViewModels/
├── Views/
└── Resources/en.lproj/Localizable.strings
```

## Core modules

Shared code lives in the separate repository
[`artemis-ios-core-modules`](https://github.com/ls1intum/artemis-ios-core-modules).
The app consumes it as a Swift package with `.upToNextMajor`. Its targets are
`APIClient`, `ArtemisMarkdown`, `Common`, `DesignLibrary`, `Login`, `Account`, `OpenAPI`, `ProfileInfo`, `PushNotifications`, `SharedModels`, `SharedServices` and `UserStore`.
Check there first before you write a utility, a view, a model or a request. The Android app and Themis use the same server API, so shared models and the OpenAPI definition are valuable beyond this app.

## Rules

**ARCH-1 Put code in the module of its feature.** A view, view model, service or model that serves one feature MUST live in that feature's module. Code that two modules need MUST NOT be copied. Move it down into a lower module or into the core modules.

**ARCH-2 Respect the dependency direction.** A module MUST depend only on the targets declared for it in `ArtemisKit/Package.swift`. Feature modules MUST NOT depend on each other in a cycle. Route between features through the `Navigation` module (`NavigationController`, `Paths`, deep link handlers), not through direct view references.

**ARCH-3 Reuse before you add.** Before you add a type, check whether the app or the core modules already provide it: `APIClient`, `DataState`, `UserFacingError`, `DataStateView`, `ArtemisAsyncImage`, `ArtemisMarkdownView`, the padding tokens, an existing service. You MUST NOT introduce a second mechanism for something that already has one. If the existing component lacks a capability, extend it. If it lives in the core modules, extend it there (`ARCH-4`).

**ARCH-4 Shared code belongs in the core modules.** Models of the server API, markdown rendering, design components, networking and anything that another Artemis client could use MUST go into `artemis-ios-core-modules` through a pull request there. Then bump the dependency in `ArtemisKit/Package.swift` and `Package.resolved` here. Keep payload models as plain `Codable` structs with no presentation logic, so they can move without changes. Put formatting, titles and state derivation in separate types in the feature module.

**ARCH-5 No new targets or third-party dependencies without approval.** A new Swift package target or a new external dependency MUST be agreed with the maintainers before the work starts. Describe in the pull request why the existing modules and the platform frameworks are not enough. Prefer Apple frameworks. Dependencies are updated by Renovate, not by hand.

**ARCH-6 Keep the layers separate.** The flow is `View → ViewModel → Service protocol → ServiceImpl → APIClient`.
- Views render state and forward user actions. They MUST NOT call a service or `APIClient` themselves.
- View models own the state of a screen and call services. They MUST NOT import `SwiftUI` views or build UI.
- Services own all server communication (`NET-1`).
- Business rules that can be tested without UI (selection, filtering, scoring, state derivation) SHOULD live in small value types that view models use.

*Legacy:* `Quiz` view models call the generated OpenAPI client directly. Do not extend that pattern. Put new calls into a service.

**ARCH-7 Platform baseline.** The minimum deployment target is iOS 26 (`.iOS(.v26)` in `Package.swift`). Code MUST build and run on iOS 26 and on the newest SDK that CI uses. Use current APIs and MUST NOT add `#available` checks or fallbacks for iOS versions below 26. If a newer OS changes a system style, use system components so that the app adopts it (`UI-4`).

**ARCH-8 Resources stay with their module.** Strings, images and other resources belong in `Resources/` of the module that uses them. A resource that is shared by modules belongs in `DesignLibrary`. Do not duplicate assets. Bundled web or data files MUST be necessary, small, license-compatible and listed with their license in the repository.

**ARCH-9 State has one owner.** Each piece of state has exactly one owning view or view model. Pass it down as a value, a `Binding` or an `@Environment` value. Do not mirror state in two places and synchronize it by hand. Global singletons exist only for the service factories and for the account session. Do not add more.
