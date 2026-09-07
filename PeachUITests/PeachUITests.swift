//
//  PeachUITests.swift
//  PeachUITests
//
//  Created by Alexander Paul on 8/31/26.
//

import XCTest

final class PeachUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testCompactTranscriptAndRecordingStates() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--feedback-ui-tests"]
        app.launch()
        let meeting = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Feedback test meeting")).firstMatch
        XCTAssertTrue(meeting.waitForExistence(timeout: 5))
        meeting.tap()
        XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 3))
        let full = app.buttons["View full transcript"]
        for _ in 0..<6 where !full.isHittable { app.swipeUp() }
        XCTAssertTrue(full.isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Compact transcript preview"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        full.tap()
        XCTAssertTrue(app.navigationBars["Transcript"].waitForExistence(timeout: 3))
        app.buttons["Transcript actions"].tap()
        XCTAssertTrue(app.buttons["Edit transcript"].waitForExistence(timeout: 2))
        app.buttons["Rename speaker"].tap()
        XCTAssertTrue(app.navigationBars["Rename speaker"].waitForExistence(timeout: 2))
        app.textFields["New name"].tap()
        app.textFields["New name"].typeText("Alex")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Alex")).firstMatch.waitForExistence(timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let attachments = app.buttons["Add attachment"]
        for _ in 0..<3 where !attachments.isHittable { app.swipeUp() }
        XCTAssertTrue(attachments.isHittable)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let record = app.buttons["Record meeting"]
        XCTAssertTrue(record.waitForExistence(timeout: 3))
        record.tap()
        XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 3))
        let recording = XCTAttachment(screenshot: app.screenshot())
        recording.name = "Recording workspace"
        recording.lifetime = .keepAlways
        add(recording)
        app.buttons["Pause recording"].tap()
        XCTAssertTrue(app.buttons["Resume recording"].exists)
        app.buttons["Resume recording"].tap()
        XCTAssertTrue(app.buttons["Pause recording"].exists)
        app.buttons["Minimize recording"].tap()
        XCTAssertTrue(app.buttons["Active meeting recording"].waitForExistence(timeout: 3))
        app.buttons["Active meeting recording"].tap()
        app.buttons["Pause recording"].tap()
        app.buttons["Minimize recording"].tap()
        XCTAssertTrue(app.buttons["Paused meeting recording"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testSavedChatScopeAndSources() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--feedback-ui-tests"]
        app.launch()
        XCTAssertFalse(app.buttons["Ask Peach by voice"].exists)
        app.buttons["Ask Peach"].tap()
        let input = app.textFields["Chat question"]
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        input.tap(); input.typeText("Summarize my meetings")
        app.buttons["chat-send"].tap()
        XCTAssertTrue(app.staticTexts["Preview answer"].waitForExistence(timeout: 3))
        let source = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "[s1]")).firstMatch
        XCTAssertTrue(source.exists)
        source.tap()
        XCTAssertTrue(app.navigationBars["Source"].waitForExistence(timeout: 3))
        app.buttons["Done"].tap()
        app.buttons["Chat actions"].tap()
        app.buttons["New chat"].tap()
        app.buttons["Chat actions"].tap()
        app.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["Chat history"].waitForExistence(timeout: 3))
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "chat-history-")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 3))
        saved.tap()
        XCTAssertTrue(app.staticTexts["Preview answer"].waitForExistence(timeout: 3))
        app.buttons["All meetings"].tap()
        app.buttons["Feedback test meeting"].tap()
        XCTAssertFalse(app.staticTexts["Preview answer"].exists)
        XCTAssertTrue(app.buttons["Feedback test meeting"].exists)
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Single meeting chat"; image.lifetime = .keepAlways; add(image)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
