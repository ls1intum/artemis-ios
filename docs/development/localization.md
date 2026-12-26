# Localization

The app is available in English and German. Every module that shows text has one String Catalog, `Resources/Localizable.xcstrings`, with both languages. Xcode generates a typed symbol for every key (`STRING_CATALOG_GENERATE_SYMBOLS`, which is on for Swift package targets), so a missing or misspelled key is a compile error. The symbols are members of `LocalizedStringResource` and internal to the module that owns the catalog.

```json
"membersLabel" : {
  "extractionState" : "manual",
  "localizations" : {
    "de" : { "stringUnit" : { "state" : "translated", "value" : "%lld Mitglieder" } },
    "en" : { "stringUnit" : { "state" : "translated", "value" : "%lld Members" } }
  }
}
```

```swift
Text(.cancel)                                       // no argument, in a view that takes a LocalizedStringResource
Text(String(localized: .membersLabel(memberCount))) // with an argument
.accessibilityLabel(String(localized: .membersLabel(memberCount)))
```

A module that needs strings only needs a catalog in its `Resources` folder. SwiftPM processes it, `defaultLocalization: "en"` in `ArtemisKit/Package.swift` makes English the development language, and the module reads its own table through its own bundle, also when the module runs inside the notification or widget extension. There is no plugin and no extra dependency. `ArtemisWidgetExtension` has its own catalog for the name and the description of the widget and for the titles of its App Intents. App Intents accepts no generated symbols, so these titles are the only literal keys: `LocalizedStringResource("calendarIntentTitle", defaultValue: "Select course")`. iOS uses German only in an app or extension that declares it, so `CFBundleLocalizations` in the `Info.plist` of the app and of both extensions lists `en` and `de`.

## Rules

**L10N-1 One catalog per module, in English and German.** All user-visible text MUST be a key in the module's `Resources/Localizable.xcstrings`. The catalog has `sourceLanguage` `en`, and every entry has `extractionState` `manual`. English is the source language and German is complete: every key MUST have a non-empty text in the state `translated` in both `en` and `de`, with the same format arguments. A change that adds or rewords an English text changes the German text too. German addresses the user with "du" and uses the wording of the Artemis web client. You MUST NOT add another language, another table, a `.strings` file, a `.stringsdict` file or a lookup helper (for example a `Copy.text("key")` function). Wording that depends on a count uses a plural variation of the key in the catalog.

**L10N-2 Always read strings through the generated symbols.** Use `.<key>` for every user-visible string: `String(localized: .<key>)` where an API wants a `String` (accessibility labels, hints and values, alerts, error messages, `navigationTitle` with a computed title, model properties) and the shorthand `Text(.<key>)`, `Button(.<key>)`, `Label(.<key>, systemImage:)` or `.navigationTitle(.<key>)` in views. Use the shorthand only for a key without arguments. A key with arguments in a view is `Text(String(localized: .<key>(argument)))`, because `Text(.<key>(argument))` would interpret Markdown in the argument, and arguments often come from the server. You MUST NOT use `NSLocalizedString`, `String(localized: "literal")`, `Bundle.localizedString(forKey:)`, `LocalizedStringKey` or `LocalizedStringResource("literal")` for text that you write. A string literal in `Text("…")`, `Button("…")`, `Label("…")` or `.navigationTitle("…")` is also a violation, because the literal bypasses the typed key.

**L10N-3 Name keys by feature in camelCase.** A key is `lowerCamelCase`, starts with the feature or screen (`reviewDenied`, `quizTrainingStart`) and describes the text, not its place in the layout. Xcode derives the symbol from it (`quizTrainingStart` becomes `.quizTrainingStart`, and `quiz_training_start` or `quiz.training.start` too). Values are written as short sentences in sentence case, without a trailing period for labels and with one for full sentences. A key MUST NOT be defined twice.

**L10N-4 One key per sentence.** Do not assemble sentences from translated fragments by concatenation or interpolation (`"\(a) of \(b) \(word)"`). Write one key with format arguments (`%@` for strings, `%lld` for integers). Xcode generates a typed function parameter for each argument (`String` and `Int`). Wording that depends on a count MUST be correct for every count, for example `Members: 3`, or MUST use a plural variation (see `replyCount` in the catalog of `Messages`).

**L10N-5 Server text stays as it is.** Text that comes from the server (titles, messages, feedback) is shown unchanged and is not looked up. Do not try to translate it, and do not put user-generated text into a localizable key.

**L10N-6 Remove strings with their UI.** When you delete or replace a view, delete its keys in the same change. Unused keys MUST NOT remain in `Localizable.xcstrings`.

**L10N-7 Keep the catalog manual.** Xcode generates the symbols at every build and nothing generated is committed. Edit the catalog in Xcode or as JSON, and keep `extractionState` `manual` on every key: Xcode generates a symbol only for such keys, so a key in another state makes the code that uses it fail to compile. If Xcode adds an entry that you did not write (for example `%@ %@` with `shouldTranslate` `false`), a string literal in a view caused it. Replace the literal with a key and remove the entry. A key must stay unique after Xcode has turned it into a symbol (`a.b` and `aB` both become `.aB`). `StringCatalogTests` checks the format and the languages of every catalog.

**L10N-8 Format values with the system.** Dates, times, durations, numbers, percentages, scores, file sizes and lists MUST use `FormatStyle`, `Date.formatted`, `Duration`, `ByteCountFormatStyle` and `ListFormatStyle`, which follow the user's locale and region settings. Do not hard-code date patterns, decimal separators or unit abbreviations. The number of decimals for course scores comes from the course (`accuracyOfScores`), not from a constant.

**L10N-9 Write for everyone.** Keep texts short and in plain language. Describe what happened and what the user can do next in error messages. Do not blame the user, and do not show internal identifiers, status codes or exception text.
