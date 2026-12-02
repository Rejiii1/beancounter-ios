import XCTest

/// Walks the app with placeholder store data (-demo -store) and saves App
/// Store screenshots of it in use. Run with the Screenshots scheme; the
/// "App Store screenshots" workflow exports the attachments.
final class StoreScreenshotTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
    }

    func testStoreScreenshots() {
        launch(tab: "ledger", appearance: "light")
        snap("1-payoff")

        app.swipeUp()
        pause()
        snap("4-together")

        launch(tab: "log", appearance: "light", detailed: true)
        app.swipeUp()
        pause()
        type("18", into: "dose")
        type("38.5", into: "yield")
        tapIfExists(app.buttons["Done"])
        let timer = app.buttons["shotTimer"]
        if timer.waitForExistence(timeout: 3) {
            timer.tap()
            Thread.sleep(forTimeInterval: 3.4)
            snap("2-dial-in")
            timer.tap()
        }

        launch(tab: "log", appearance: "light")
        tapIfExists(app.buttons["Latte"])
        snap("3-quick-log")

        launch(tab: "beans", appearance: "light")
        snap("5-beans")

        launch(tab: "history", appearance: "light")
        snap("6-history")

        launch(tab: "ledger", appearance: "dark")
        snap("7-dark")
    }

    private func launch(tab: String, appearance: String, detailed: Bool = false) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-store", "-tab", tab, "-appearance", appearance] + (detailed ? ["-detailed"] : [])
        app.launch()
        pause()
    }

    private func type(_ text: String, into id: String) {
        let field = app.textFields[id].firstMatch
        guard field.waitForExistence(timeout: 3) else { return }
        field.tap()
        field.typeText(text)
    }

    private func tapIfExists(_ e: XCUIElement) {
        if e.waitForExistence(timeout: 2) { e.tap() }
        pause()
    }

    private func pause() { Thread.sleep(forTimeInterval: 1.5) }

    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
