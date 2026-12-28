import XCTest

@MainActor
enum Harness {
    /// Launches on the Favorites board with the first-launch sheet off.
    static func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        let board = arguments.contains("-board") ? [] : ["-board", "FAV"]
        app.launchArguments = ["-skipIntro", "YES"] + board + arguments
        app.launch()
        return app
    }

    static func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Finds a toolbar item, looking in the system overflow menu if it is not on the bar.
    static func toolbarItem(_ identifier: String, label: String, in app: XCUIApplication) -> XCUIElement {
        let item = element(identifier, in: app)
        if item.waitForExistence(timeout: 3) { return item }
        let named = app.buttons[label].firstMatch
        if named.exists { return named }
        let more = app.buttons["More"].firstMatch
        if more.waitForExistence(timeout: 3) { more.tap() }
        if item.waitForExistence(timeout: 2) { return item }
        return app.buttons[label].firstMatch
    }

    /// The Done or Cancel button that every sheet has.
    static func closeButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label IN %@", ["Done", "Cancel", "Close"])).firstMatch
    }
}
