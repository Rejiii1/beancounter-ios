import XCTest

/// The path App Review takes: a fresh install, setup, then the first cup.
final class FirstRunTests: XCTestCase {
    func testSetupThenLogFirstCup() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-onboarding"]
        app.launch()

        let next = app.buttons["Next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
        let name = app.textFields["Your name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3), "Next didn't move to the name page")
        name.tap()
        name.typeText("Sample Person")
        app.buttons["Next"].tap()

        let machine = app.textFields["Breville Bambino"]
        XCTAssertTrue(machine.waitForExistence(timeout: 3), "Next didn't move to the machine page")
        machine.tap()
        machine.typeText("Sample machine")
        app.buttons["Start logging"].tap()

        let logTab = app.tabBars.buttons["Log"]
        XCTAssertTrue(logTab.waitForExistence(timeout: 5), "Setup didn't finish")
        logTab.tap()
        let logButton = app.buttons["Log 1 coffee"]
        XCTAssertTrue(logButton.waitForExistence(timeout: 3))
        logButton.tap()
        XCTAssertTrue(app.staticTexts["1 cups"].waitForExistence(timeout: 5), "Logging didn't reach the ledger")
    }
}
