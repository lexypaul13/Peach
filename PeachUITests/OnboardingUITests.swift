import XCTest

final class OnboardingUITests: XCTestCase {
    @MainActor func testMicrophoneRequestInSetupShowsReadyWithoutStartingRecording() {
        let app = launch(["--onboarding-installed"])
        reachSetup(app)
        let allow = app.buttons["onboarding-microphone"]
        XCTAssertTrue(allow.waitForExistence(timeout: 5))
        if !allow.isHittable { app.swipeUp() }
        allow.tap()
        XCTAssertTrue(app.otherElements["microphone-ready"].exists || app.staticTexts["Microphone ready"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Pause recording"].exists)
        XCTAssertTrue(app.buttons["setup-continue"].isEnabled)
    }
    @MainActor func testDeniedMicrophoneOffersSettingsAndKeepsLibraryAccessible() {
        let app = launch(["--onboarding-installed", "--onboarding-microphone-denied"])
        reachSetup(app)
        let allow = app.buttons["onboarding-microphone"]
        if !allow.isHittable { app.swipeUp() }
        allow.tap()
        XCTAssertTrue(app.buttons["microphone-settings"].waitForExistence(timeout: 3))
        app.buttons["setup-continue"].tap()
        XCTAssertTrue(app.buttons["new-recording"].waitForExistence(timeout: 5))
    }
    override func setUpWithError() throws { continueAfterFailure = false }
    @MainActor private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--onboarding-ui-tests", "--onboarding-reset"] + extra
        app.launch()
        return app
    }
    @MainActor private func reachSetup(_ app: XCUIApplication) {
        let next = app.buttons["onboarding-next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        snapshot(app, "Recording introduction")
        next.tap(); snapshot(app, "Summary introduction")
        next.tap(); snapshot(app, "Private chat introduction")
        next.tap()
        XCTAssertTrue(app.buttons["setup-continue"].waitForExistence(timeout: 5))
    }
    @MainActor private func snapshot(_ app: XCUIApplication, _ name: String) {
        let item = XCTAttachment(screenshot: app.screenshot()); item.name = name; item.lifetime = .keepAlways; add(item)
    }
    @MainActor func testNewUserMustInstallBeforeEnteringPeachAndCanReplayIntroduction() {
        let app = launch()
        reachSetup(app)
        XCTAssertFalse(app.buttons["setup-continue"].isEnabled)
        XCTAssertFalse(app.buttons["new-recording"].exists)
        app.buttons["setup-download"].tap()
        XCTAssertTrue(app.buttons["Pause download"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["setup-download-progress"].firstMatch.exists)
        XCTAssertFalse(app.buttons["setup-continue"].isEnabled)
        let ready = NSPredicate(format: "isEnabled == true")
        expectation(for: ready, evaluatedWith: app.buttons["setup-continue"])
        waitForExpectations(timeout: 15)
        snapshot(app, "All AI components verified")
        app.buttons["setup-continue"].tap()
        XCTAssertTrue(app.buttons["new-recording"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Pause recording"].exists)
        app.buttons["Settings"].tap()
        app.swipeUp()
        let about = app.buttons["About Peach"]
        XCTAssertTrue(about.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Download AI"].exists)
        about.tap()
        XCTAssertTrue(app.buttons["onboarding-next"].waitForExistence(timeout: 3))
        app.buttons["onboarding-next"].tap(); app.buttons["onboarding-next"].tap()
        XCTAssertEqual(app.buttons["onboarding-next"].label, "Done")
        app.buttons["onboarding-next"].tap()
        XCTAssertTrue(about.waitForExistence(timeout: 3))
    }
    @MainActor func testPauseAndRelaunchCannotBypassSetup() {
        let app = launch(["--onboarding-waiting"])
        reachSetup(app)
        app.buttons["setup-download"].tap()
        XCTAssertTrue(app.staticTexts["Waiting for Wi-Fi"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Pause download"].tap()
        XCTAssertTrue(app.buttons["Resume download"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["setup-continue"].isEnabled)
        app.terminate()
        app.launchArguments = ["--onboarding-ui-tests"]
        app.launch()
        XCTAssertTrue(app.buttons["setup-continue"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["setup-continue"].isEnabled)
        XCTAssertFalse(app.buttons["new-recording"].exists)
    }
    @MainActor func testUnsupportedDeviceHasExplanationAndNoDownloadAction() {
        let app = launch(["--onboarding-unsupported"])
        reachSetup(app)
        XCTAssertTrue(app.staticTexts["This device isn’t supported"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["setup-download"].exists)
        XCTAssertFalse(app.buttons["setup-continue"].isEnabled)
        snapshot(app, "Unsupported device explanation")
    }
    @MainActor func testFailedDownloadHasClearRetryAndKeepsTheGateClosed() {
        let app = launch(["--onboarding-failure"])
        reachSetup(app)
        app.buttons["setup-download"].tap()
        XCTAssertTrue(app.buttons["Retry download"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["setup-continue"].isEnabled)
        snapshot(app, "Recoverable setup failure")
        app.buttons["Retry download"].tap()
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: app.buttons["setup-continue"])
        waitForExpectations(timeout: 15)
        XCTAssertFalse(app.buttons["Retry download"].exists)
    }
    @MainActor func testExistingUserKeepsLibraryAccess() {
        let app = launch(["--onboarding-existing"])
        XCTAssertTrue(app.buttons["new-recording"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["onboarding-next"].exists)
    }
    @MainActor func testLargeTextAndReduceMotionCanReachReadySetup() {
        let app = launch(["--onboarding-installed", "--onboarding-large-text", "--onboarding-reduce-motion"])
        reachSetup(app)
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: app.buttons["setup-continue"])
        waitForExpectations(timeout: 5)
        XCTAssertTrue(app.buttons["setup-continue"].isHittable)
        snapshot(app, "Setup with accessibility text")
    }
}
