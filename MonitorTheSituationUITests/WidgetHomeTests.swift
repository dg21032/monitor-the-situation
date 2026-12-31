import XCTest

/// Puts the real widget on the Home Screen and taps its refresh button.
@MainActor
final class WidgetHomeTests: XCTestCase {
    func testRefreshButtonLoadsWithoutTheApp() throws {
        continueAfterFailure = false
        let app = Harness.launch(["-board", "STR"])
        sleep(40) // The app loads the board and hands it to the widget.
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.terminate()

        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.5)
        let edit = home.buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "No Edit button")
        edit.tap()
        let add = home.buttons["Add Widget"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "No Add Widget item")
        add.tap()
        let search = home.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20), "No widget search")
        search.tap()
        search.typeText("Awareness")
        sleep(4)
        let row = home.collectionViews.cells.matching(NSPredicate(format: "label CONTAINS[c] 'Awareness'")).firstMatch
        let text = home.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Awareness'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10) || text.exists, "The widget isn't in the gallery")
        (row.exists ? row : text).tap()
        sleep(5)
        let confirm = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "No button to add it")
        confirm.tap()
        sleep(4)
        let done = home.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() }

        sleep(50) // Until the app's own load is more than a minute old.
        let refresh = home.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Refresh'")).firstMatch
        XCTAssertTrue(refresh.waitForExistence(timeout: 20), "No refresh button")
        refresh.tap()
        sleep(40)
    }
}
