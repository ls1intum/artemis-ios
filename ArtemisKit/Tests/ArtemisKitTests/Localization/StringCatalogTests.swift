import Foundation
import XCTest

private struct CatalogFile: Decodable {
    let sourceLanguage: String
    let strings: [String: CatalogEntry]
}

private struct CatalogEntry: Decodable {
    let extractionState: String?
    let shouldTranslate: Bool?
    let localizations: [String: CatalogLocalization]?
}

private struct CatalogLocalization: Decodable {
    let stringUnit: CatalogUnit?
    let variations: CatalogVariations?
}

private struct CatalogUnit: Decodable {
    let state: String
    let value: String
}

private struct CatalogVariations: Decodable {
    let plural: [String: [String: CatalogUnit]]
}

/// The rules for the String Catalogs of the modules (`L10N-1`, `L10N-7`): English only, every key written by hand, no old format.
final class StringCatalogTests: XCTestCase {
    private let pluralForms = ["zero", "one", "two", "few", "many", "other"]

    private var sourcesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources")
    }

    private func catalogs() throws -> [String: CatalogFile] {
        let modules = try FileManager.default.contentsOfDirectory(at: sourcesDirectory, includingPropertiesForKeys: nil)
        var result: [String: CatalogFile] = [:]
        for module in modules {
            let url = module.appending(path: "Resources/Localizable.xcstrings")
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            result[module.lastPathComponent] = try JSONDecoder().decode(CatalogFile.self, from: Data(contentsOf: url))
        }
        return result
    }

    func testEveryModuleThatShowsTextHasACatalog() throws {
        let modules = Set(try catalogs().keys)
        let expected: Set = [
            "ArtemisKit", "Calendar", "CourseRegistration", "CourseView", "Dashboard", "Faq", "Iris", "Messages", "Navigation",
            "Notifications", "Quiz", "Search"
        ]
        XCTAssertTrue(expected.isSubset(of: modules), "Missing catalogs: \(expected.subtracting(modules).sorted())")
    }

    func testCatalogsAreEnglishOnlyAndWrittenByHand() throws {
        for (module, catalog) in try catalogs() {
            XCTAssertEqual(catalog.sourceLanguage, "en", "\(module) must use English as the source language")
            for (key, entry) in catalog.strings {
                XCTAssertEqual(entry.extractionState, "manual", "\(module).\(key) must be written by hand, not extracted from code")
                XCTAssertNil(entry.shouldTranslate, "\(module).\(key) must be a real key, not an extracted literal")
                XCTAssertEqual(entry.localizations?.keys.sorted(), ["en"], "\(module).\(key) must have English text only")
            }
        }
    }

    func testEveryKeyIsTranslatedInEnglish() throws {
        for (module, catalog) in try catalogs() {
            for (key, entry) in catalog.strings {
                let localization = try XCTUnwrap(entry.localizations?["en"], "\(module).\(key) has no English text")
                if let unit = localization.stringUnit {
                    XCTAssertEqual(unit.state, "translated", "\(module).\(key)")
                    XCTAssertFalse(unit.value.isEmpty, "\(module).\(key) is empty")
                } else {
                    let forms = try XCTUnwrap(localization.variations?.plural, "\(module).\(key) has neither text nor plural forms")
                    XCTAssertTrue(forms.keys.contains("other"), "\(module).\(key) needs the plural form other")
                    XCTAssertTrue(Set(forms.keys).isSubset(of: Set(pluralForms)), "\(module).\(key)")
                    for (form, unit) in forms {
                        XCTAssertEqual(unit["stringUnit"]?.state, "translated", "\(module).\(key).\(form)")
                    }
                }
            }
        }
    }

    func testNoOldStringsFilesRemain() throws {
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: sourcesDirectory, includingPropertiesForKeys: nil))
        let old = enumerator.compactMap { $0 as? URL }.filter { ["strings", "stringsdict"].contains($0.pathExtension) }
        XCTAssertEqual(old.map(\.lastPathComponent), [], "Move the strings to the module's Localizable.xcstrings")
    }
}
