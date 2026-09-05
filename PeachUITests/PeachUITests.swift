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
    func testAskPeachSimulatedVoiceFlow() throws {
        let app = XCUIApplication()
        app.launch()

        let homeMicrophone = app.buttons["Ask Peach by voice"]
        XCTAssertTrue(homeMicrophone.waitForExistence(timeout: 3))
        homeMicrophone.tap()

        XCTAssertTrue(app.staticTexts["Ask Peach"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["LISTENING · TAP STOP TO ASK"].exists)

        let stopListening = app.buttons["Stop listening and ask"]
        XCTAssertTrue(stopListening.exists)
        stopListening.tap()

        XCTAssertTrue(
            app.staticTexts["What follow-ups are still open?"].waitForExistence(timeout: 2)
        )
        XCTAssertTrue(app.buttons["Close Ask Peach"].exists)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
