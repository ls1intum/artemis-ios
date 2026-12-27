//
//  ArtemisUITests.swift
//  ArtemisUITests
//
//  Created by Anian Schleyer on 02.06.24.
//  Copyright © 2024 orgName. All rights reserved.
//

import XCTest

@MainActor
final class ArtemisUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        try await super.setUp()
        app = XCUIApplication()
        // The app shows prepared demo data instead of a server when it is started for screenshots.
        app.launchArguments += ["-ARTEMIS_SCREENSHOTS", "YES", "-ui_testing"]
        // The steps below find the buttons by their English names.
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    }

    /// Keeps a screenshot of the screen in the test results, where it can be exported from the xcresult bundle.
    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    
    /// Answers the question of the system whether the app may send notifications, so that it is not in the screenshots.
    private func allowNotifications() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 10) {
            allow.tap()
        }
    }

    func testTakeScreenshots() {
        app.launch()
        allowNotifications()

        snapshot("01Dashboard")

        // Navigate to course details
        app.staticTexts["Interactive Learning"].tap()

        snapshot("02CourseView")

        // Navigate to messages tab, which is in a tab bar on the iPhone and in a row at the top on the iPad
        app.buttons["Messages"].firstMatch.tap()

        // Accept code of conduct
        let accept = app.buttons["Accept"]
        if accept.exists {
            accept.tap()
        }

        snapshot("03MessagesView")
    }
}
