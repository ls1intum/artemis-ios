# Swift style

The compiler and SwiftLint enforce part of this. SwiftLint runs in strict mode (`scripts/lint.sh`), configured in [`.swiftlint.yml`](../../.swiftlint.yml). CI fails on any lint violation and on any compiler or tool warning.
Follow the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/) for everything that is not covered here.

The package and the app targets build in the Swift 6 language mode, so the compiler reports a data race as an error. The core modules are built the same way.

## Rules

**SWIFT-1 Use Observation.** Observable state is an `@Observable` class. A view owns its view model with `@State` and receives it with `@Bindable` or as a plain property. New code MUST NOT use `ObservableObject`, `@Published`, `@StateObject`, `@ObservedObject`, `@EnvironmentObject` or Combine pipelines. Mark view models and other types that drive UI with `@MainActor`.
- `@State private var model = Model()` evaluates its default value once. A view model that needs arguments from the initializer MUST be declared with `@LazyViewModel` (module `Extensions`) instead. `@State` evaluates a value that the initializer assigns every time the parent builds the view, so a view model that loads data or subscribes in its initializer would do that again on every update of the parent.
- `@ObservationIgnored` belongs on stored `var`s that must not trigger view updates (cancellables, tasks, counters, callbacks). `@Observable` never observes a `let`, with or without `private`, so do not annotate it.

*Legacy:* `BaseViewModel` of the core modules is `@Observable` since 22.0.0, and its subclasses add `@Observable` themselves. `UserSession` is `@Observable` since 23.0.0. The app no longer uses Combine, so do not add it back.

**SWIFT-2 Use structured concurrency.** Write asynchronous code with `async`/`await`.
- You MUST NOT use completion handlers, `DispatchQueue`, `OperationQueue`, `Timer`-driven polling, or `Thread.sleep` in new code. Use `Task.sleep(for:)` and `AsyncSequence`.
- Start work from `.task` or `.task(id:)`. A plain `Task { }` is allowed in an event handler. Keep its handle if it must be cancelled, and cancel it when it is replaced or when the owner goes away.
- `Task.detached`, `@unchecked Sendable`, `nonisolated(unsafe)` and `MainActor.assumeIsolated` MUST NOT be used without a comment that states the invariant that makes them safe.
- Data that crosses an isolation boundary is `Sendable`: service protocols are `Sendable` and their implementations are `final` with immutable state, models are value types, and a closure that runs on another thread is `@Sendable`. State that several threads change sits behind a `Mutex` (module `Synchronization`) or in an actor.
- Treat `CancellationError` as normal control flow, not as a failure to show.

**SWIFT-3 Zero warnings, zero lint violations.** Build and test output MUST contain no compiler warnings. SwiftLint `--strict` MUST report nothing. Fix the cause. You MUST NOT silence a warning with a blanket suppression or by disabling a rule for a file or a module. A `// swiftlint:disable:next <rule>` is allowed for one line and MUST be followed by a comment that says why. Do not change `.swiftlint.yml` to make a change pass.

**SWIFT-4 Keep units small.** The limits come from `.swiftlint.yml`: a function body has at most 60 lines, a type body at most 400 lines, a line at most 200 characters, cyclomatic complexity below the warning threshold of 13, nesting of types at most 3 levels and of functions at most 5. Split the code instead of raising a limit. A SwiftUI `body` counts as a function body, so extract subviews.

**SWIFT-5 Name things plainly and keep one type per file.**
- Types are `UpperCamelCase`, everything else `lowerCamelCase`. Names say what a thing is or does, without abbreviations (`id` and `URL` are fine).
- A file has one primary type, and the file is named after it. Extensions that add a protocol conformance or a distinct concern go into `Type+Concern.swift`.
- Use the established suffixes: `…View`, `…ViewModel`, `…Service`, `…ServiceImpl`, `…ServiceFactory`, `…Request`. Do not create types named `Manager`, `Helper`, `Utils` or `Handler` when a precise name exists.
- Booleans read as assertions (`isLoading`, `hasUnsavedChanges`). Functions that mutate read as verbs, functions that return read as nouns.
- New files start with their imports. Do not commit Xcode's generated `File.swift` header or a header that names the wrong file.

**SWIFT-6 Minimize access.** Declare everything `private` first. Widen to `internal` only when another file needs it, and to `public` only when another module needs it. Do not mark things `public` to make a test compile; use `@testable import`. Put the access modifier on the extension only when all members share it (`extension_access_modifier`).

**SWIFT-7 Handle errors, do not hide them.**
- `try!`, `as!`, `fatalError` without a message and force unwraps (`!`) are not allowed outside of tests and previews. Unwrap with `guard let` or `if let`.
- `try?` is allowed only when failure is irrelevant, and a comment says so. Never use it to drop an error that the user or a log should see.
- An empty `catch` is not allowed. Handle the error, convert it into state, or rethrow it.
- Prefer typed, `Equatable` error enums over strings for errors that you branch on.

**SWIFT-8 Model state with types.** Prefer `struct` and `enum` over classes, and `let` over `var`. Represent the states of a screen or a flow as one enum (`DataState` is the model). Do not combine several booleans such as `isLoading`, `hasFailed` and `isEmpty` that can contradict each other. Make a state type `Equatable` when tests or `.task(id:)` compare it.

**SWIFT-9 No stringly typed code.** Keys, message names, notification names, user default keys, route names and JavaScript bridge names are enums or constants, declared once and used everywhere. A raw string literal MUST NOT appear in more than one place.

**SWIFT-10 Leave no dead code.** Do not commit unused code, unused parameters, unused imports, commented-out code, debug `print` statements or `TODO`s without a linked issue. Delete code that your change makes unused, including strings (`L10N-6`), assets, tests and helpers. Use the shared `log` from the `Common` module for diagnostics, and never log personal data.

**SWIFT-11 Comment the why.** Add a `///` documentation comment to every type and every non-obvious function whose purpose is not clear from its name, and say why, not what. Comments describe the code as it is. Update or delete a comment when you change the code that it describes. Do not narrate the change in comments (no "now", "new", "fixed", "previously").

**SWIFT-12 Prefer the standard library and value semantics.** Use `first(where:)`, `contains(where:)`, `reduce(into:)`, `compactMap` and `sorted` instead of manual loops, in the forms that the enabled SwiftLint rules prefer. Use `Date.FormatStyle`, `Measurement`, `Duration` and `URL` APIs instead of manual string handling (`L10N-8`). Do not add an extension on a standard type for one call site.
