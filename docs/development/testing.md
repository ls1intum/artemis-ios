# Testing

Tests live in `ArtemisKit/Tests/ArtemisKitTests/`, grouped by feature (`Messages/`, `Results/`, and so on). They are XCTest tests.

## Running the tests

Run the complete suite with the shared `ArtemisKitHostedTests` scheme. It uses `ArtemisKitTestHost`, a minimal app with a real window scene, and starts no production services.

```sh
xcodebuild test -project Artemis.xcodeproj -scheme ArtemisKitHostedTests \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -skipMacroValidation -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO
```

To run one test class, add `-only-testing:ArtemisKitHostedTests/<ClassName>`. The target is `ArtemisKitHostedTests`, not `ArtemisKitTests`.
Run lint with `scripts/lint.sh`. `scripts/test.sh` runs the whole suite on a new simulator and checks the log for warnings, as CI does. The tests of the automation scripts live in `scripts/tests/` and run with `bash scripts/tests/<name>_test.sh`.

## App Store screenshots

`scripts/screenshots.sh [OUTPUT_DIRECTORY]` takes the screenshots of the App Store listing with the UI test `ArtemisUITests.testTakeScreenshots`. It creates a simulator of the largest iPhone and of the largest iPad, sets a clean status bar (9:41, full battery and signal), runs the test on each and exports the screenshots that the test attaches to its results to `build/screenshots/<DISPLAY_TYPE>/<NAME>.png`. `DISPLAY_TYPE` is the name that App Store Connect gives to the size (`APP_IPHONE_69` and `APP_IPAD_PRO_3GEN_129`). Apple scales these two sizes to all smaller devices. The app is started with `-ARTEMIS_SCREENSHOTS YES`, so it shows the demo data of the core modules instead of a server and needs no login. The `take-screenshots` workflow runs the script on the Mac agent when someone starts it, and keeps the images as the artifact `app-store-screenshots`.

To add a screenshot, navigate to the screen in `testTakeScreenshots` and call `snapshot("NN<Name>")`. The number sorts the screenshots in the listing. The demo data decides what a screen shows: a screen that sends a request to the real server shows an error, because the demo has no login.

## Rules

**TEST-1 Use XCTest.** Write tests with `XCTest` and `XCTestCase`, like all existing tests. Do not introduce Swift Testing or a third-party test framework until the project migrates as a whole. Mark tests that touch UI or view models with `@MainActor`. Write asynchronous tests as `async throws` methods.

**TEST-2 Every behavior change has a test that fails without it.** A bug fix MUST come with a regression test that fails on the old code. A feature MUST come with tests of its logic: view model state transitions, services, parsing, selection, filtering, scoring, formatting and error mapping. Check that the test fails when you remove your change. Do not delete or weaken an existing test to make a change pass. Update it only when the intended behavior changes, and explain why in the pull request.

**TEST-3 Test through the seams the architecture provides.**
- View models receive their service through the initializer (`NET-2`). Test them with a fixture or stub that conforms to the service protocol.
- Test services against recorded payloads. Decode the payload with the same decoder that the app uses, and assert on the decoded model and on the request that is built (`resourceName`, `params`, `method`).
- Test UI only where the behavior is the point (lifecycle, layout changes, focus). Use `makeTestWindow(frame:)` from `Tests/ArtemisKitTests/Messages/TestWindow.swift` and the hosted scheme.

**TEST-4 Tests are deterministic and offline.** A test MUST NOT contact a network, depend on the clock, the locale, the time zone, the current date or the order of other tests, or use `Thread.sleep` or a fixed `Task.sleep` to wait for a result. Wait for a condition with a bounded polling loop or with `await`. Do not start local HTTP servers. Control the order of concurrent events with continuations or an actor, and assert the outcome that the user sees, for example that a slow older response does not overwrite a newer selection (`NET-7`). Use `UserDefaults` suites, temporary directories and in-memory stores that you create and remove in the test.

**TEST-5 Name and assert precisely.**
- Name a test after the behavior: `testStaleResponseDoesNotReplaceNewerSelection`, not `testLoad2`. One behavior per test.
- Use the most specific assertion: `XCTAssertEqual`, `XCTAssertNil`, `XCTAssertIdentical`, `XCTUnwrap`, not `XCTAssertTrue(a == b)`. SwiftLint enforces this (`xct_specific_matcher`).
- Do not write `return XCTFail(…)` in a function that returns `Void` (`return_value_from_void_function`). Make error types `Equatable` and compare them with `XCTAssertEqual(error as? MyError, .expected)`, or use `XCTUnwrap`, or `guard … else { XCTFail(…); return }`.
- Give every assertion a message when the failure would otherwise be unclear.
- Test code follows the same style rules as production code (`SWIFT-3` to `SWIFT-10`).

**TEST-6 Fixtures are real in shape and anonymous in content.** Store payload fixtures as JSON files in a `Fixtures/` folder next to the tests and list them as test resources in `Package.swift`. Record them from a real server response, or follow the server's real schema. They MUST NOT contain tokens, cookies, real names, e-mail addresses, student work or any other personal data. Keep fixtures as small as the test allows.

**TEST-7 Do not merge failing, flaky or skipped tests.** The full suite MUST pass locally and in CI. Do not mark a test as skipped or expected to fail to get green. A flaky test is a bug. Find the race, remove it, or delete the test and say why. If a test fails only in your environment, prove that it fails the same way on the unchanged code (for example with the previous implementation) and state that in the pull request, so that reviewers know to look at CI.

**TEST-8 Test warnings are build warnings.** Compiler and tool warnings in the test build fail CI the same as in the app build (`scripts/check-build-warnings.sh`). Unused variables, deprecated API and unhandled results in tests MUST be fixed.

**TEST-9 Keep tests fast and isolated.** The whole suite runs in well under a minute on a warm machine. A test creates what it needs and cleans up (`addTeardownBlock`, `defer`). A test MUST NOT rely on state left by another test, on global singletons that it did not reset, or on the production account session.
