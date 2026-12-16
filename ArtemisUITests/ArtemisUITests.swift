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
    }

    /// Keeps a screenshot of the screen in the test results, where it can be exported from the xcresult bundle.
    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    
    func testTakeScreenshots() {
        app.launch()

        snapshot("01Dashboard")
        
        // Navigate to course details
        app.staticTexts["Interactive Learning"].tap()
        
        snapshot("02CourseView")
        
        // Navigate to messages tab
        app.tabBars.firstMatch.buttons["Messages"].tap()
        
        // Accept code of conduct
        let accept = app.buttons["Accept"]
        if accept.exists {
            accept.tap()
        }
        
        snapshot("03MessagesView")
    }
}
