import XCTest

/// Walks the shell. Nothing here depends on what the network returns.
@MainActor
final class SmokeUITests: XCTestCase {
    func testSwitchesBoardsByTab() {
        let app = Harness.launch()
        let markets = Harness.element("board.tab.MKT", in: app)
        XCTAssertTrue(markets.waitForExistence(timeout: 15))
        markets.tap()
        expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: markets)
        waitForExpectations(timeout: 5)
        // The page has to follow the tab, not only the highlight.
        let tile = app.buttons["Open S&P 500, priority 1"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: tile)
        waitForExpectations(timeout: 5)
    }

    func testStartsOnTheChosenBoard() {
        let app = Harness.launch(["-board", "MKT"])
        let tile = app.buttons["Open S&P 500, priority 1"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: tile)
        waitForExpectations(timeout: 8)
    }

    func testOpensTheBrief() throws {
        let app = Harness.launch()
        XCTAssertTrue(Harness.element("board.tab.FAV", in: app).waitForExistence(timeout: 15))
        let brief = Harness.element("mode.brief", in: app)
        try XCTSkipUnless(brief.exists, "A wide display shows the brief beside the tiles.")
        brief.tap()
        expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: brief)
        waitForExpectations(timeout: 5)
    }

    func testOpensAndClosesTheCommandBar() {
        let app = Harness.launch()
        let search = Harness.toolbarItem("toolbar.search", label: "Search", in: app)
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        search.tap()
        let close = Harness.closeButton(in: app)
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    }

    func testFocusOnAndOff() {
        let app = Harness.launch()
        let focus = Harness.toolbarItem("toolbar.focus", label: "Focus", in: app)
        XCTAssertTrue(focus.waitForExistence(timeout: 15))
        focus.tap()
        let exit = Harness.element("focus.exit", in: app)
        XCTAssertTrue(exit.waitForExistence(timeout: 5))
        exit.tap()
        XCTAssertTrue(exit.waitForNonExistence(timeout: 5))
    }

    func testOpensSettings() {
        let app = Harness.launch()
        XCTAssertTrue(Harness.element("board.tab.FAV", in: app).waitForExistence(timeout: 15))
        let rail = Harness.element("rail.settings", in: app)
        let settings = rail.exists ? rail : Harness.toolbarItem("toolbar.settings", label: "Settings", in: app)
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }
}
