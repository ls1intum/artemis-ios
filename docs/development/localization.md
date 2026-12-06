# Localization

The app is English only. Every module that shows text has one `Resources/en.lproj/Localizable.strings`, and the code reads it through [R.swift](https://github.com/mac-cain13/R.swift) (`R.string.localizable`). The R.swift build plugin generates a typed accessor for every key, so a missing or misspelled key is a compile error.

```swift
// Resources/en.lproj/Localizable.strings
"membersLabel" = "%d Members";

// Code
Text(R.string.localizable.membersLabel(memberCount))
```

A module that needs strings declares the `RswiftGeneratePublicResources` plugin and the `RswiftLibrary` dependency in `ArtemisKit/Package.swift`, like the existing modules.

## Rules

**L10N-1 One English table per module.** All user-visible text MUST be a key in the module's `Resources/en.lproj/Localizable.strings`. You MUST NOT add another language folder, another `.strings` table, a `.xcstrings` catalog or a lookup helper (for example a `Copy.text("key")` function). The project does not ship translations. If that changes, it changes for the whole app in one pull request.

**L10N-2 Always read strings through R.swift.** Use `R.string.localizable.<key>()` for every user-visible string, including accessibility labels, hints and values, alerts, buttons, placeholders, navigation titles and error messages. You MUST NOT use `NSLocalizedString`, `String(localized:)`, `Bundle.localizedString(forKey:)` or `LocalizedStringKey` for text that you write. A string literal in `Text("…")`, `Button("…")`, `Label("…")` or `.navigationTitle("…")` is also a violation, because the literal bypasses the typed key.

*Legacy:* a few views still build plural forms with `Text("^[\(count) \(R.string.localizable.reply())](inflect: true)")`, which concatenates fragments. Convert them to one key per sentence when you change those lines.

**L10N-3 Name keys by feature in camelCase.** A key is `lowerCamelCase`, starts with the feature or screen (`reviewDenied`, `quizTrainingStart`) and describes the text, not its place in the layout. The R.swift accessor is derived from it. Values are written as short sentences in sentence case, without a trailing period for labels and with one for full sentences. A key MUST NOT be defined twice.

**L10N-4 One key per sentence.** Do not assemble sentences from translated fragments by concatenation or interpolation (`"\(a) of \(b) \(word)"`). Write one key with format arguments (`%@` for strings, `%d` or `%i` for integers, `%f` for decimals). R.swift generates a typed function parameter for each argument. Wording that depends on a count MUST be correct for every count, for example `Members: 3`, or MUST use a `.stringsdict` entry.

**L10N-5 Server text stays as it is.** Text that comes from the server (titles, messages, feedback) is shown unchanged and is not looked up. Do not try to translate it, and do not put user-generated text into a localizable key.

**L10N-6 Remove strings with their UI.** When you delete or replace a view, delete its keys in the same change. Unused keys MUST NOT remain in `Localizable.strings`.

**L10N-7 Regenerate after changes.** R.swift runs as a build tool plugin, so a new key is available after the next build. If the build claims that a key that you can see in the file does not exist, the plugin output is stale. Delete the cached output of that module in derived data (`Build/Intermediates.noindex/BuildToolPluginIntermediates/artemiskit.output/<Module>`) and build again. Do not commit generated R.swift files.

**L10N-8 Format values with the system.** Dates, times, durations, numbers, percentages, scores, file sizes and lists MUST use `FormatStyle`, `Date.formatted`, `Duration`, `ByteCountFormatStyle` and `ListFormatStyle`, which follow the user's locale and region settings. Do not hard-code date patterns, decimal separators or unit abbreviations. The number of decimals for course scores comes from the course (`accuracyOfScores`), not from a constant.

**L10N-9 Write for everyone.** Keep texts short and in plain language. Describe what happened and what the user can do next in error messages. Do not blame the user, and do not show internal identifiers, status codes or exception text.
