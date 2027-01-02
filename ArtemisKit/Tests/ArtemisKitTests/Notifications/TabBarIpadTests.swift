import Navigation
import SwiftUI
import XCTest
@testable import CourseView

/// The course buttons next to the floating tab bar come and go with the search, but the tabs have to keep their state.
@MainActor
final class TabBarIpadTests: XCTestCase {
    func testTheTabsKeepTheirStateWhenTheSearchIsOpened() throws {
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 1024, height: 1366))
        var identities: Set<UUID> = []
        let host = UIHostingController(rootView: tabs(selected: .exercise) { identities.insert($0) })
        window.rootViewController = host
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        for tab in [TabIdentifier.search, .exercise] {
            host.rootView = tabs(selected: tab) { identities.insert($0) }
            window.layoutIfNeeded()
        }

        XCTAssertEqual(identities.count, 1)
    }

    private func tabs(selected: TabIdentifier, onUpdate: @escaping (UUID) -> Void) -> some View {
        TabBarIpad(selectedTab: selected, isPad: true) {
            StatefulContent(selected: selected, onUpdate: onUpdate)
        }
        .environment(\.horizontalSizeClass, .regular)
        .environment(NavigationController())
    }
}

private struct StatefulContent: View {
    @State private var identity = UUID()
    let selected: TabIdentifier
    let onUpdate: (UUID) -> Void

    var body: some View {
        onUpdate(identity)
        return Text(verbatim: "\(selected)")
    }
}
