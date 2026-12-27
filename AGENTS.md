# AGENTS.md

Guidance for AI coding agents and people working on Artemis iOS, the native iPhone and iPad client of the Artemis learning platform.
This file is a summary. The binding rules, with reasons and examples, are in [`docs/development/`](docs/development/README.md). Every rule has an ID (for example `NET-1`) that you can cite.
**MUST** and **MUST NOT** are requirements. The rules apply to new and changed code.

## Project facts

- Swift package `ArtemisKit` with feature modules in `ArtemisKit/Sources/<Module>`. The app target is in `Artemis/`. Shared code is in the separate package [`artemis-ios-core-modules`](https://github.com/ls1intum/artemis-ios-core-modules) (`APIClient`, `Common`, `SharedModels`, `DesignLibrary`, `ArtemisMarkdown`, …).
- iOS 26 minimum, Swift 6 language mode with strict concurrency, SwiftUI, Observation, String Catalogs with generated symbols for strings.
- Branch from `develop`. Pull requests target `develop` and are squash-merged.

## Commands

```sh
# Full test suite. This is the only supported way to run tests.
xcodebuild test -project Artemis.xcodeproj -scheme ArtemisKitHostedTests \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -skipMacroValidation -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO

# One test class: add  -only-testing:ArtemisKitHostedTests/<ClassName>
scripts/lint.sh        # strict SwiftLint with the pinned version
```

## Rules in short

**Architecture** ([details](docs/development/architecture.md))
- `ARCH-1/2` Put code in the module of its feature. Respect the dependency direction in `Package.swift`. Route between features through `Navigation`.
- `ARCH-3` Reuse before you add. Never create a second mechanism for something that exists.
- `ARCH-4` Shared models, markdown, design components and networking belong in the core modules. Keep payload models plain `Codable` DTOs without presentation logic.
- `ARCH-5` No new SPM target or third-party dependency without approval.
- `ARCH-6` View → ViewModel → Service protocol → ServiceImpl → `APIClient`. Views never call services or `APIClient`.
- `ARCH-7` iOS 26 baseline. No `#available` fallbacks for older versions.

**Networking and services** ([details](docs/development/networking-and-services.md))
- `NET-1` All server calls go through `APIClient` (generated OpenAPI client or an `APIRequest`). No own `URLSession`, no custom transport, no manual tokens.
- `NET-2/3` A service is `protocol XService` + `XServiceImpl` + `enum XServiceFactory { static let shared }` in `Services/XService/`, injected into view models with the factory as the default. One nested request type per endpoint.
- `NET-4` Return `DataState`/`NetworkResponse` (or a documented `Equatable` error type that keeps the HTTP status). Never leak `APIClientError` to views.
- `NET-5` Decode into `Codable` models. No `JSONSerialization` to read fields, no custom date strategies.
- `NET-7/8` After every `await`, check that the result is still current. Resolve server links against the signed-in base URL.

**Swift** ([details](docs/development/swift-style.md))
- `SWIFT-1` `@Observable` and `@MainActor` for view models. No `ObservableObject`, `@Published` or Combine in new code.
- `SWIFT-2` async/await and `.task`. No completion handlers, `DispatchQueue` or `Thread.sleep`. No `Task.detached` or `@unchecked Sendable` without a stated invariant.
- `SWIFT-3` Zero compiler warnings and zero SwiftLint violations. Never disable a rule to pass. Do not edit `.swiftlint.yml` for a change.
- `SWIFT-4` Function bodies ≤ 60 lines, type bodies ≤ 400, lines ≤ 200. Split instead of suppressing.
- `SWIFT-5/6` One primary type per file, named after it. `private` first. Established suffixes (`View`, `ViewModel`, `Service`, `ServiceImpl`, `Request`).
- `SWIFT-7` No `try!`, `as!` or `!` outside tests. No empty `catch`. `try?` only with a comment.
- `SWIFT-8/9` Model state as one enum. No stringly typed keys or names.
- `SWIFT-10/11` No dead or commented-out code, no `print`, no `TODO` without an issue. Comments explain why and never narrate the change.

**SwiftUI and design** ([details](docs/development/ui-and-design.md))
- `UI-1/2` SwiftUI first. Web content uses `WebView` + `WebPage`, never a wrapped `WKWebView`. UIKit wrappers only where SwiftUI has no equivalent.
- `UI-3` Markdown is `ArtemisMarkdownView`, remote images are `ArtemisAsyncImage`, async states are `DataStateView`. Do not add a second renderer or sanitizer.
- `UI-4` Use `DesignLibrary` spacing tokens, system components and styles, and semantic colors. Do not hard-code materials or radii.
- `UI-5` Routes and deep links live in `Navigation`.
- `UI-6/7/8` Small views without logic. Adapt to every iPhone and iPad size. Handle loading, empty and failure states with a retry.
- `UI-9` Accessibility is part of done: labels from the String Catalog, Dynamic Type text styles, 44 pt targets, no color-only meaning, checked with VoiceOver, the largest text size and dark mode.

**Localization** ([details](docs/development/localization.md))
- `L10N-1/2` English is the source language and German is complete: every key has both, and there is no other language. Every user-visible string is a key in the module's `Resources/Localizable.xcstrings`, read through its generated symbol: `Text(.camelCase)` or `String(localized: .camelCase(argument))`. No `NSLocalizedString`, `String(localized: "literal")`, literals in `Text`, other tables or lookup helpers.
- `L10N-4` One key per sentence with format arguments. No concatenated fragments.
- `L10N-6/8` Delete keys with their UI. Format dates and numbers with `FormatStyle`.

**Testing** ([details](docs/development/testing.md))
- `TEST-1/2` XCTest. Every behavior change ships a test that fails without it. Never weaken a test to get green.
- `TEST-3/4` Test view models through the service protocol with fixtures. No network, no wall-clock sleeps, no local servers. Control concurrent ordering explicitly.
- `TEST-5` No `return XCTFail(…)`. Use `XCTAssertEqual` with `Equatable` errors.
- `TEST-6/7` Anonymous JSON fixtures. No failing, flaky or skipped tests.

**Pull requests** ([details](docs/development/pull-requests.md))
- `PR-1` Title and commits: `` `Area`: Imperative summary `` (for example `` `Quiz`: Fix questions retaining checked options ``).
- `PR-2/3` One concern per PR. Stacked PRs target their parent and merge it again when it changes. Merge `develop` into the branch. No force-push after review has started.
- `PR-4` The description states what, why, how to test, what you really ran, and known limits. It never contains stale or unverified claims.
- `PR-6` Run lint, the full suite and the warnings check locally before you push. Push once per round.
- `PR-7` CI needs a different `APP_VERSION_NUMBER` than `main` for PRs to `develop`. Agree on who bumps it.
- `PR-8` Answer every review comment. Resolve a thread only when it is fully addressed.
- `PR-9` No tokens or personal data anywhere.

## Working agreement for agents

1. **Read before you write.** Find the existing component, pattern and test for what you are about to build, and follow it. Open the relevant document in `docs/development/`.
2. **Verify, never assume.** Run the commands above and report their actual output. Do not claim that tests or lint pass without running them. Do not invent APIs, files, endpoints, localization keys or test results.
3. **Stay in scope.** Change what the task needs. Do not refactor unrelated code, rename files, reformat, update dependencies or touch `.swiftlint.yml`, `Package.resolved`, workflows or `project.xcproj` unless the task is about them.
4. **Ask before you** add a target or a dependency, change the core modules, bump the app version, add a permission or entitlement, delete a test, deviate from a MUST rule, or do anything destructive to the repository (force-push, hard reset, deleting branches or files that you did not create).
5. **Leave the codebase better and consistent.** Remove what your change makes unused. When you find code that breaks a rule, bring it in line if you touch it substantially. Otherwise mention it and leave it alone.
6. **Protect people's data.** No tokens, cookies, names, e-mail addresses or student work in code, fixtures, logs, screenshots or descriptions.
7. **Report honestly.** Say what you changed, what you ran, what failed and what you did not check.
