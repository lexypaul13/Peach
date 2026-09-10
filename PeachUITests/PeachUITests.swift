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
        XCTAssertTrue(app.buttons["Back"].exists)
        XCTAssertFalse(app.buttons["Edit notes"].exists)
        XCTAssertFalse(app.buttons["Edit decisions"].exists)
        XCTAssertFalse(app.buttons["Regenerate meeting"].exists)
        let full = app.buttons["View full transcript"]
        for _ in 0..<6 where !full.isHittable { app.swipeUp() }
        XCTAssertTrue(full.isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Compact transcript preview"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        full.tap()
        XCTAssertTrue(app.staticTexts["Transcript"].waitForExistence(timeout: 3))
        app.buttons["Transcript actions"].tap()
        XCTAssertTrue(app.buttons["Edit transcript"].waitForExistence(timeout: 2))
        app.buttons["Rename speaker"].tap()
        XCTAssertTrue(app.navigationBars["Rename speaker"].waitForExistence(timeout: 2))
        app.textFields["New name"].tap()
        app.textFields["New name"].typeText("Alex")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Alex")).firstMatch.waitForExistence(timeout: 3))
        app.buttons["Back"].tap()
        let attachments = app.buttons["Add attachment"]
        for _ in 0..<3 where !attachments.isHittable { app.swipeUp() }
        XCTAssertTrue(attachments.isHittable)
        app.buttons["Back"].tap()
        let record = app.buttons["new-recording"]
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
    func testFullSummaryScrollEditingAndReturnToTranscript() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--feedback-ui-tests"]
        app.launch()
        let meeting = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Feedback test meeting")).firstMatch
        XCTAssertTrue(meeting.waitForExistence(timeout: 5))
        meeting.tap()
        let full = app.buttons["View full summary"]
        for _ in 0..<4 where !full.isHittable { app.swipeUp() }
        XCTAssertTrue(full.isHittable)
        full.tap()
        let scroll = app.scrollViews["full-summary-scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 3))
        let end = app.staticTexts["End of detailed summary."]
        XCTAssertFalse(end.isHittable)
        for _ in 0..<15 where !end.isHittable { scroll.swipeUp() }
        XCTAssertTrue(end.isHittable)
        XCTAssertTrue(app.buttons["Back"].isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Full summary scrolled to end"; screenshot.lifetime = .keepAlways; add(screenshot)
        app.buttons["Summary actions"].tap()
        app.buttons["Edit summary"].tap()
        XCTAssertTrue(app.textViews["Summary"].waitForExistence(timeout: 3))
        XCTAssertTrue((app.textViews["Summary"].value as? String)?.contains("End of detailed summary.") == true)
        app.buttons["Cancel"].tap()
        app.buttons["Back"].tap()
        let transcript = app.buttons["View full transcript"]
        for _ in 0..<5 where !transcript.isHittable { app.swipeUp() }
        XCTAssertTrue(transcript.isHittable)
        let attachments = app.buttons["Add attachment"]
        for _ in 0..<3 where !attachments.isHittable { app.swipeUp() }
        XCTAssertTrue(attachments.isHittable)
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
        XCTAssertTrue(app.staticTexts["What's on your mind?"].exists)
        XCTAssertTrue(app.staticTexts["Preview mode · sample responses"].exists)
        input.tap(); input.typeText("Summarize my meetings")
        app.buttons["chat-send"].tap()
        XCTAssertTrue(app.staticTexts["Preview answer"].waitForExistence(timeout: 3))
        app.buttons["chat-sources"].tap()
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
    func testRecordingSheetDraftAndSearchContinuity() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--feedback-ui-tests"]
        app.launch()
        app.buttons["new-recording"].tap()
        XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Active meeting recording"].exists)
        // Drag the sheet header to minimize, without pausing or saving the recording.
        let start = app.buttons["Minimize recording"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        XCTAssertTrue(app.buttons["Active meeting recording"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["recording-draft"].exists)
        XCTAssertTrue(app.buttons["Ask Peach"].exists)
        XCTAssertFalse(app.buttons["new-recording"].exists)
        let home = XCTAttachment(screenshot: app.screenshot())
        home.name = "Recording draft and compact strip"; home.lifetime = .keepAlways; add(home)

        app.buttons["Search"].tap()
        let field = app.textFields["Search saved transcripts"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Active meeting recording"].exists)
        app.buttons["Active meeting recording"].tap()
        XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Active meeting recording"].exists)
        app.buttons["Pause recording"].tap()
        app.buttons["Minimize recording"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Paused meeting recording"].exists)
        app.buttons["Back"].tap()
        app.buttons["recording-draft"].tap()
        XCTAssertTrue(app.buttons["Resume recording"].waitForExistence(timeout: 3))
        app.buttons["Finish"].tap()
        XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Resume recording"].exists)
        XCTAssertFalse(app.buttons["Paused meeting recording"].exists)
        XCTAssertFalse(app.staticTexts["Nothing is recording now."].exists)
        let saved = XCTAttachment(screenshot: app.screenshot())
        saved.name = "Recording sheet becomes saved meeting"; saved.lifetime = .keepAlways; add(saved)
        app.buttons["Ask about this meeting"].tap()
        XCTAssertTrue(app.textFields["Chat question"].waitForExistence(timeout: 3))
        app.navigationBars["Ask Peach"].buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 3))
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons["new-recording"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["recording-draft"].exists)
        XCTAssertFalse(app.buttons["Paused meeting recording"].exists)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
