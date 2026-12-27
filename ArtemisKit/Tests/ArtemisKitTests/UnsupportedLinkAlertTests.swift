import SwiftUI
import XCTest
@testable import Navigation

/// Hosts the presentation levels of the app: the root, the course as a full screen cover above it, and a sheet with
/// content inside the course. A link that cannot be opened is reported by the level that shows it.
@MainActor
final class UnsupportedLinkAlertTests: XCTestCase {
    private let link = URL(string: "foo:bar")

    /// Without animations the presentations and the alert are on screen as soon as they are presented, so the test
    /// does not depend on how long UIKit needs for a transition while other tests have windows open.
    override func setUp() async throws {
        UIView.setAnimationsEnabled(false)
    }

    override func tearDown() async throws {
        UIView.setAnimationsEnabled(true)
    }

    func testAlertAppearsOnRootWithoutOpenCourse() async throws {
        let levels = PresentationLevels()
        let (window, host) = try show(levels)
        defer { window.isHidden = true }
        try await waitUntil { levels.root.open != nil }

        levels.root.open?(try XCTUnwrap(link))
        try await waitUntil { host.presentedViewController is UIAlertController }

        XCTAssertTrue(
            host.presentedViewController is UIAlertController,
            "The alert must be presented above the root. \(describePresentation(of: host, in: window))")
    }

    func testAlertAppearsAboveOpenCourseWithoutClosingIt() async throws {
        let levels = PresentationLevels(isCourseOpen: true)
        let (window, host) = try show(levels)
        defer { window.isHidden = true }
        // The content of a presentation can be mounted later than UIKit presents it, so the content tells when it is there.
        try await waitUntil { levels.course.open != nil }
        let course = try XCTUnwrap(host.presentedViewController, "The course must be open before the link arrives")
        try await waitUntilPresented(course)

        levels.course.open?(try XCTUnwrap(link))
        try await waitUntil { course.presentedViewController is UIAlertController }

        XCTAssertTrue(
            course.presentedViewController is UIAlertController,
            "The alert must be presented above the open course. \(describePresentation(of: host, in: window))")
        XCTAssertIdentical(host.presentedViewController, course, "The course stays open")
    }

    func testAlertAppearsAboveSheetInsideCourseWithoutClosingIt() async throws {
        let levels = PresentationLevels(isCourseOpen: true, isSheetOpen: true)
        let (window, host) = try show(levels)
        defer { window.isHidden = true }
        // The content of the sheet is mounted before UIKit has set the sheet as the presented controller of the course.
        try await waitUntil { levels.sheet.open != nil && host.presentedViewController?.presentedViewController != nil }
        let course = try XCTUnwrap(host.presentedViewController)
        let sheet = try XCTUnwrap(course.presentedViewController, "The sheet must be open before the link arrives")
        try await waitUntilPresented(course)
        try await waitUntilPresented(sheet)

        levels.sheet.open?(try XCTUnwrap(link))
        try await waitUntil { sheet.presentedViewController is UIAlertController }

        XCTAssertTrue(
            sheet.presentedViewController is UIAlertController,
            "The alert must be presented above the sheet. \(describePresentation(of: host, in: window))")
        XCTAssertIdentical(course.presentedViewController, sheet, "The sheet stays open")
        XCTAssertIdentical(host.presentedViewController, course, "The course stays open")
    }

    private func show(_ levels: PresentationLevels) throws -> (UIWindow, UIViewController) {
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIHostingController(rootView: PresentationLevelsHost(levels: levels))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        return (window, host)
    }

    /// UIKit does not present on a view controller that is still being presented, so a link must not arrive before the
    /// presentation is complete. The content of a presentation appears before UIKit has finished it.
    private func waitUntilPresented(_ controller: UIViewController) async throws {
        try await waitUntil {
            !controller.isBeingPresented && controller.transitionCoordinator == nil && controller.view.window != nil
        }
    }

    /// What is on screen, for the message of a failure that happens only on a loaded machine.
    private func describePresentation(of host: UIViewController, in window: UIWindow) -> String {
        var chain = [String(describing: type(of: host))]
        var controller: UIViewController? = host
        while let presented = controller?.presentedViewController {
            let state = presented.isBeingPresented ? "being presented" : "presented"
            chain.append("\(type(of: presented)) (\(state))")
            controller = presented
        }
        let scene = window.windowScene.map { String(describing: $0.activationState) } ?? "none"
        return "Presented: \(chain.joined(separator: " > ")). Window visible: \(!window.isHidden), scene state: \(scene)."
    }

    /// Waits up to ten seconds and fails when the condition does not hold by then, so that a presentation that never
    /// happens is reported as that and not as a missing controller further down.
    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<1000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "Timed out waiting for the presentation", file: file, line: line)
    }
}

/// The action that opens a link in the content of one presentation level.
@MainActor
private final class LinkProbe {
    var open: OpenURLAction?
}

@MainActor
@Observable
private final class PresentationLevels {
    var isCourseOpen: Bool
    var isSheetOpen: Bool
    let root = LinkProbe()
    let course = LinkProbe()
    let sheet = LinkProbe()

    init(isCourseOpen: Bool = false, isSheetOpen: Bool = false) {
        self.isCourseOpen = isCourseOpen
        self.isSheetOpen = isSheetOpen
    }
}

private struct LinkProbeView: View {
    @Environment(\.openURL) private var openURL
    let probe: LinkProbe

    var body: some View {
        Color.clear
            .onAppear { probe.open = openURL }
    }
}

private struct PresentationLevelsHost: View {
    @Bindable var levels: PresentationLevels

    var body: some View {
        LinkProbeView(probe: levels.root)
            .fullScreenCover(isPresented: $levels.isCourseOpen) {
                LinkProbeView(probe: levels.course)
                    .sheet(isPresented: $levels.isSheetOpen) {
                        LinkProbeView(probe: levels.sheet)
                            .handlesContentLinks()
                    }
                    .handlesContentLinks()
            }
            .handlesContentLinks()
    }
}
