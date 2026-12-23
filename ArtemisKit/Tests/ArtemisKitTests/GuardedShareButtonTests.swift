import SwiftUI
import UIKit
import XCTest
@testable import Navigation

/// The share sheet of an image or a file is out of reach until the user confirmed what its origin needs.
@MainActor
final class GuardedShareButtonTests: XCTestCase {
    /// Stands in for the `ShareLink` and records whether it is shown and can be pressed.
    private struct Probe: View {
        @Environment(\.isEnabled) private var isEnabled
        let state: Locked<Bool?>

        var body: some View {
            Text(verbatim: "Share")
                .onChange(of: isEnabled, initial: true) { _, isEnabled in
                    state.value = isEnabled
                }
        }
    }

    private func show(_ view: some View) throws -> UIWindow {
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        return window
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<250 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    func testOnlyAPublicConversationSharesAtOnce() async throws {
        for (origin, isShown) in [(ShareOrigin.publicConversation, true), (.privateConversation, false), (.courseMaterial, false)] {
            let state = Locked<Bool?>(nil)
            let window = try show(GuardedShareButton(item: 1, origin: origin) { _ in Probe(state: state) })
            defer { window.isHidden = true }

            if isShown {
                try await wait(until: { state.value != nil })
            } else {
                try await Task.sleep(for: .milliseconds(300))
            }

            XCTAssertEqual(state.value != nil, isShown, "\(origin)")
        }
    }

    func testCourseMaterialIsSharedOnlyWithThePermission() async throws {
        let state = Locked<Bool?>(nil)
        let window = try show(CopyrightWarning { Probe(state: state) })
        defer { window.isHidden = true }
        try await wait(until: { state.value != nil })
        XCTAssertFalse(try XCTUnwrap(state.value))

        let permission = try XCTUnwrap(permissionSwitch(in: window))
        XCTAssertFalse(permission.isOn)
        permission.setOn(true, animated: false)
        permission.sendActions(for: .valueChanged)
        try await wait(until: { state.value == true })

        XCTAssertTrue(try XCTUnwrap(state.value))
    }

    private func permissionSwitch(in view: UIView) -> UISwitch? {
        view as? UISwitch ?? view.subviews.lazy.compactMap { self.permissionSwitch(in: $0) }.first
    }
}
