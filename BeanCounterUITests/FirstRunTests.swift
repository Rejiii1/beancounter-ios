import XCTest

/// The path App Review takes: a fresh install, setup, then the first cup.
final class FirstRunTests: XCTestCase {
    func testSetupThenLogFirstCup() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-onboarding"]
        app.launch()

        let next = app.buttons["Next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        edgeTap(next)
        let name = app.textFields["Your name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3), "Next didn't move to the name page")
        name.tap()
        name.typeText("Sample Person")
        edgeTap(app.buttons["Next"])

        let machine = app.textFields["Breville Bambino"]
        XCTAssertTrue(machine.waitForExistence(timeout: 3), "Next didn't move to the machine page")
        machine.tap()
        machine.typeText("Sample machine")
        edgeTap(app.buttons["Start logging"])

        let logTab = app.tabBars.buttons["Log"]
        XCTAssertTrue(logTab.waitForExistence(timeout: 5), "Setup didn't finish")
        logTab.tap()
        let logButton = app.buttons["Log 1 coffee"]
        XCTAssertTrue(logButton.waitForExistence(timeout: 3))
        edgeTap(logButton)
        XCTAssertTrue(app.staticTexts["1 cups"].waitForExistence(timeout: 5), "Logging didn't reach the ledger")
    }

    /// Taps near the left end of a wide button, away from its text, the way a
    /// thumb often does. Catches buttons where only the label text is hittable.
    private func edgeTap(_ button: XCUIElement) {
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).tap()
    }
}
