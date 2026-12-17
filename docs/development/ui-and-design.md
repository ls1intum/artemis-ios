# SwiftUI and design

The app targets iOS 26 and later and is built to look and behave like a current system app on iPhone and iPad. We get this by using the platform's own components, not by imitating them.

## Rules

**UI-1 SwiftUI first.** New screens and components MUST be written in SwiftUI. Use `UIViewRepresentable` or `UIViewControllerRepresentable` only when SwiftUI has no equivalent (for example `PDFKit`, `AVKit` playback controls or the native rich text editor). State the reason in a `///` comment on the wrapper. A wrapper MUST forward lifecycle and state both ways, clean up in `dismantleUIView`, and stay as small as possible. Do not reach into the UIKit view hierarchy from SwiftUI code.

**UI-2 Web content uses the SwiftUI `WebView`.** Show web content with `WebView` and `WebPage` (iOS 26). Do not wrap `WKWebView`. Configure the page through `WebPage.Configuration`, restrict navigation with a `WebPage.NavigationDeciding` that allows only the content that you ship or expect, use a non-persistent data store for content that is not the Artemis web client, and talk to the page through `callJavaScript` and registered message handlers. Reload the page when the web content process ends (`NavigationError.webContentProcessTerminated`). Show web content only when the app cannot present the data natively. Do not load remote pages into the app for features that the server API offers natively.

**UI-3 Use the shared components for rich content.**
- Render markdown and rich text with `ArtemisMarkdownView` from `ArtemisMarkdown`. You MUST NOT add another markdown renderer or an HTML sanitizer. If it lacks a capability (for example a block type), add it to `ArtemisMarkdown` in the core modules (`ARCH-4`).
- Load remote images with `ArtemisAsyncImage`.
- Use `DataStateView` for the loading, success and failure states of a `DataState`.
- Plain strings without markup use `Text`. Do not run text through the markdown renderer unless it can contain markdown.

**UI-4 Use the design library and system styles.** Spacing uses the `CGFloat` tokens of `DesignLibrary` (`.xs`, `.s`, `.m`, `.l`, `.xl`, `.buttonMinSize`) instead of literal numbers. Use system components and styles (`List`, `Form`, `NavigationStack`, `Button` styles including `.glass` and `.glassProminent`, `ContentUnavailableView`, toolbars, sheets, `ProgressView`) instead of custom drawing. Do not hard-code materials, corner radii or colors that a system style provides. Use semantic colors and `.tint`, so that light and dark mode and new OS styles apply without changes. Colors that the app defines come from the asset catalog.

**UI-5 Navigate through the `Navigation` module.** Routes and deep links are declared in `Navigation` (`Paths`, `NavigationController`, deep link handlers). A feature that can be opened from a link or a notification MUST register its route there. Do not present screens through ad-hoc global state.

**UI-6 Keep views small and free of logic.**
- A view describes UI. Anything that decides, filters, formats or sorts lives in the view model or in a value type, where it is testable (`ARCH-6`).
- Extract a subview when a `body` approaches the 60-line limit or when part of it has its own state or is reused.
- `@State` properties are `private`. Derive values instead of storing a copy. Do not mutate state from `body`.
- Do not use `AnyView`. Use `@ViewBuilder`, generics or `Group`.
- Identify `ForEach` content by stable identity, never by `\.self` of a mutable value or by index when the collection can change.

**UI-7 Adapt to every size.** Layouts MUST work on iPhone and on iPad in every window size, orientation and in Split View, Slide Over and Stage Manager. Do not use `UIScreen.main`, device model checks or fixed frame sizes for content. Use `ViewThatFits`, `containerRelativeFrame`, size classes, `Layout` and the safe areas. Rotating the device or resizing the window MUST NOT discard user input or reload data that is already on screen.

**UI-8 Handle every state.** A screen that loads data MUST define its loading, empty, content and failure states, and the failure state MUST offer a retry (`DataStateView` provides this). Use `ContentUnavailableView` for empty results and unavailable content. A button that starts a request MUST be disabled or show progress while the request runs, so that it cannot be sent twice.

**UI-9 Accessibility is part of the feature.**
- Every control and every image that carries meaning has an accessibility label that comes from a String Catalog symbol (`L10N-2`). Decorative images are hidden from VoiceOver.
- Text uses Dynamic Type text styles (`.font(.body)`, `.headline`). Do not set fixed point sizes. Layouts MUST remain usable at the largest accessibility size, and the content MUST scroll instead of being clipped.
- Tap targets are at least 44 × 44 points (`.buttonMinSize`).
- Never convey information by color alone. Add text, a symbol or an accessibility value.
- Group related elements with `accessibilityElement(children:)`, announce important state changes, and keep the focus order logical.
- Respect Reduce Motion (`accessibilityReduceMotion`) for non-essential animation, and Increase Contrast.
- Check the screen with VoiceOver, with the largest text size and in dark mode before you ask for review. Say in the pull request that you did.

**UI-10 Keep previews working.** Reusable views SHOULD have a `#Preview` that uses fixture data and no network access. A preview MUST NOT break the build and MUST NOT contain real personal data.

**UI-11 Animation and feedback are system-like.** Use the system animations and transitions (`.animation(_:value:)`, `withAnimation`, `contentTransition`, `sensoryFeedback`) and keep durations at system defaults. Animate only in response to a state change. Do not block interaction while an animation runs.
