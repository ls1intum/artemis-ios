import Account
import XCTest
@testable import Dashboard

/// The about screen lists the libraries by name and sends bug reports to the issues of this repository, so a list entry
/// twice would break the list and a link without HTTPS would leave the app for an unsafe page.
final class AboutInformationTests: XCTestCase {
    func testBugReportsGoToTheIssuesOfThisRepository() {
        XCTAssertEqual(AboutInformation.artemis.bugReportURL.absoluteString, "https://github.com/ls1intum/artemis-ios/issues/new")
    }

    func testEveryLibraryIsListedOnce() {
        let names = AboutInformation.artemis.libraries.map(\.name)

        XCTAssertFalse(names.isEmpty)
        XCTAssertEqual(Set(names).count, names.count)
    }

    func testEveryLicenseLinksToAPageOverHTTPS() {
        for library in AboutInformation.artemis.libraries {
            XCTAssertEqual(library.licenseURL.scheme, "https", library.name)
        }
    }

    func testLibrariesAreSortedByName() {
        let names = AboutInformation.artemis.libraries.map(\.name)

        XCTAssertEqual(names, names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
    }
}
