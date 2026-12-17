import XCTest

@MainActor
final class Body_XUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testAppOpensDirectlyOnMainTabs() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(app.tabBars.firstMatch.buttons.count, 4)
        XCTAssertFalse(app.buttons["onboarding.createAccount"].exists)
    }
}
