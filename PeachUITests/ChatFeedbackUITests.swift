import XCTest

final class ChatFeedbackUITests: XCTestCase {
    private let rawError = "Peach couldn’t verify the answer’s sources. Try a more specific question or retry."
    private let partialText = "The team discussed recording feedback, but this unfinished answer has not been verified."
    private let answer = "The team agreed to keep recording feedback visible and make the chat easier to read. [s1]"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testHistoryUsesNativeSwipeAndPreservesSelectionUntilDeletion() {
        let app = launchFixture()
        XCTAssertTrue(app.buttons["Chat actions"].waitForExistence(timeout: 5))
        app.buttons["Chat actions"].tap()
        app.buttons["History"].tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "chat-history-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["All meetings"].exists)
        keepScreenshot(app, named: "Plain beige chat history")
        row.swipeLeft()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 2))
        XCTAssertTrue(row.exists, "A full swipe must not delete a conversation.")
        keepScreenshot(app, named: "Native chat history deletion")
        row.swipeRight()
        row.tap()
        XCTAssertTrue(app.buttons["chat-retry-answer"].waitForExistence(timeout: 3))
        app.buttons["Chat actions"].tap()
        app.buttons["History"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["No saved conversations yet. Start a chat with Peach and it will appear here."].waitForExistence(timeout: 3))
        keepScreenshot(app, named: "Empty chat history")
    }

    @MainActor
    func testConversationExportOffersBothFormatsAndNativeSharing() {
        let app = launchFixture()
        XCTAssertTrue(app.buttons["Chat actions"].waitForExistence(timeout: 5))
        app.buttons["Chat actions"].tap()
        app.buttons["Export conversation"].tap()
        let share = app.buttons["chat-export-share"]
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        XCTAssertTrue(app.segmentedControls.buttons["PDF"].isSelected)
        keepScreenshot(app, named: "PDF export ready")
        app.segmentedControls.buttons["Markdown"].tap()
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        XCTAssertTrue(app.segmentedControls.buttons["Markdown"].isSelected)
        share.tap()
        XCTAssertTrue(app.cells["Save to Files"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "Native conversation share sheet")
        app.cells["Save to Files"].tap()
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "Native file save destination")
    }

    @MainActor
    func testExportRecoversFromFailureAndIsDisabledWhileWritingOrEmpty() {
        let app = XCUIApplication()
        app.launchArguments = ["--chat-feedback-ui-tests", "--chat-export-failure", "--chat-feedback-slow"]
        app.launch()
        XCTAssertTrue(app.buttons["Chat actions"].waitForExistence(timeout: 5))
        app.buttons["Chat actions"].tap()
        app.buttons["Export conversation"].tap()
        let retry = app.buttons["Retry export"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["chat-export-share"].exists)
        retry.tap()
        XCTAssertTrue(app.buttons["chat-export-share"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["chat-retry-answer"].tap()
        XCTAssertTrue(app.buttons["Stop answer"].waitForExistence(timeout: 3))
        app.buttons["Chat actions"].tap()
        XCTAssertFalse(app.buttons["Export conversation"].isEnabled)
        app.buttons["New chat"].tap()
        app.buttons["Chat actions"].tap()
        XCTAssertFalse(app.buttons["Export conversation"].isEnabled)
    }

    @MainActor
    func testHistoryAndExportAtLargeTextSizes() {
        let app = XCUIApplication()
        app.launchArguments = ["--chat-feedback-ui-tests", "--chat-large-text"]
        app.launch()
        XCTAssertTrue(app.buttons["Chat actions"].waitForExistence(timeout: 5))
        app.buttons["Chat actions"].tap()
        app.buttons["History"].tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "chat-history-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        keepScreenshot(app, named: "Chat history with accessibility text")
        app.buttons["Done"].tap()
        app.buttons["Chat actions"].tap()
        app.buttons["Export conversation"].tap()
        let share = app.buttons["chat-export-share"]
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        if !share.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(share.isHittable)
        keepScreenshot(app, named: "Export with accessibility text")
    }

    @MainActor
    func testSavedMissingEvidenceAppearsAsAnAnswerWithoutErrorControls() {
        let app = XCUIApplication()
        app.launchArguments = ["--chat-feedback-ui-tests", "--chat-feedback-no-evidence"]
        app.launch()
        let answer = app.staticTexts["I couldn’t find that detail in the selected passages. Try choosing a specific meeting or narrowing the question."]
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        XCTAssertFalse(element("chat-reply-status", in: app).exists)
        XCTAssertFalse(element("chat-partial-answer", in: app).exists)
        XCTAssertFalse(element("chat-reply-details", in: app).exists)
        XCTAssertFalse(app.buttons["chat-retry-answer"].exists)
        XCTAssertTrue(app.buttons["chat-search-again"].exists)
        XCTAssertFalse(element("chat-sources", in: app).exists)
        keepScreenshot(app, named: "Missing information is a normal answer")
    }

    @MainActor
    func testFailureIsCompactAndRetainsOptionalDetails() {
        let app = launchFixture()
        let retry = app.buttons["chat-retry-answer"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "chat-retry-answer").count, 1)
        XCTAssertEqual(retry.label, "Retry")
        XCTAssertFalse(app.staticTexts["Incomplete answer"].exists)
        XCTAssertFalse(app.staticTexts[rawError].isHittable)
        XCTAssertFalse(app.staticTexts[partialText].isHittable)
        XCTAssertFalse(element("chat-standalone-error", in: app).exists)
        XCTAssertEqual(app.staticTexts.matching(identifier: "chat-reply-status").count, 1)
        keepScreenshot(app, named: "Compact failed answer")

        let details = element("chat-reply-details", in: app)
        XCTAssertTrue(details.isHittable)
        details.tap()
        XCTAssertTrue(app.staticTexts[rawError].waitForExistence(timeout: 2))
        details.tap()
        XCTAssertFalse(app.staticTexts[rawError].isHittable)

        let partial = element("chat-partial-answer", in: app)
        XCTAssertTrue(partial.isHittable)
        partial.tap()
        XCTAssertTrue(app.staticTexts[partialText].waitForExistence(timeout: 2))
        partial.tap()
        XCTAssertFalse(app.staticTexts[partialText].isHittable)
        XCTAssertEqual(app.buttons.matching(identifier: "chat-retry-answer").count, 1)
    }

    @MainActor
    func testRetryStreamsInPlaceAndShowsOnlyCompletedSources() {
        let app = launchFixture()
        let retry = app.buttons["chat-retry-answer"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        let progress = element("chat-reply-progress", in: app)
        XCTAssertTrue(progress.waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts[rawError].exists)
        XCTAssertFalse(app.staticTexts["Incomplete answer"].exists)
        XCTAssertFalse(element("chat-reply-status", in: app).exists)
        XCTAssertFalse(element("chat-standalone-error", in: app).exists)
        XCTAssertFalse(retry.exists)
        XCTAssertTrue(app.buttons["Stop answer"].exists)
        keepScreenshot(app, named: "Answer loading without an empty card")

        let answerText = app.staticTexts[answer]
        XCTAssertTrue(answerText.waitForExistence(timeout: 12))
        let sources = element("chat-sources", in: app)
        XCTAssertTrue(sources.waitForExistence(timeout: 5))
        XCTAssertFalse(progress.exists)
        XCTAssertFalse(retry.exists)
        XCTAssertFalse(element("chat-reply-status", in: app).exists)
        keepScreenshot(app, named: "Completed answer with collapsed source")

        sources.tap()
        let source = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "[s1]")).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 2))
        source.tap()
        XCTAssertTrue(app.navigationBars["Source"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Recording flow review"].exists)
        XCTAssertTrue(app.staticTexts["The team agreed to keep recording feedback visible and make the chat easier to read."].exists)
    }

    @MainActor
    func testStopLeavesOneStatusAndOneRetry() {
        let app = launchFixture(slow: true)
        let retry = app.buttons["chat-retry-answer"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        XCTAssertTrue(app.staticTexts["The team agreed"].waitForExistence(timeout: 6))
        app.buttons["Stop answer"].tap()
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "chat-retry-answer").count, 1)
        XCTAssertEqual(app.staticTexts.matching(identifier: "chat-reply-status").count, 1)
        XCTAssertFalse(app.staticTexts["Incomplete answer"].exists)
        XCTAssertFalse(app.staticTexts[rawError].exists)
        XCTAssertFalse(element("chat-standalone-error", in: app).exists)
        XCTAssertFalse(element("chat-reply-progress", in: app).exists)
        XCTAssertFalse(app.buttons["Stop answer"].exists)
        keepScreenshot(app, named: "Stopped answer with one recovery control")
    }

    @MainActor
    private func launchFixture(slow: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--chat-feedback-ui-tests"]
        if slow { app.launchArguments.append("--chat-feedback-slow") }
        app.launch()
        return app
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func keepScreenshot(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
