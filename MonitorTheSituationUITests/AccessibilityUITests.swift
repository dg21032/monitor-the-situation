import XCTest

/// Apple's accessibility audit on the screens people use most, in both appearances.
@MainActor
final class AccessibilityUITests: XCTestCase {
    func testMainScreenDark() throws { try audit([], appearance: "dark") }
    func testMainScreenLight() throws { try audit([], appearance: "light") }
    func testBriefDark() throws { try audit(["-brief", "YES"], appearance: "dark") }
    func testBriefLight() throws { try audit(["-brief", "YES"], appearance: "light") }
    func testCommandBarDark() throws { try audit(["-sheet", "command"], appearance: "dark") }
    func testCommandBarLight() throws { try audit(["-sheet", "command"], appearance: "light") }
    func testSettingsDark() throws { try audit(["-sheet", "settings"], appearance: "dark") }
    func testSettingsLight() throws { try audit(["-sheet", "settings"], appearance: "light") }

    private func audit(_ arguments: [String], appearance: String) throws {
        let app = Harness.launch(arguments + ["-appearance", appearance])
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 15))
        try app.performAccessibilityAudit(for: .all) { (issue: XCUIAccessibilityAuditIssue) -> Bool in
            // Tiles and headline rows cut long text off by design. Opening one shows all of it.
            if issue.auditType == .textClipped { return true }
            guard let element = issue.element, element.exists else { return false }
            // Disabled controls are exempt from the contrast requirement.
            if issue.auditType == .contrast && !element.isEnabled { return true }
            // System toolbar items keep their size and use the Large Content Viewer instead.
            if issue.auditType == .dynamicType && element.identifier.hasPrefix("toolbar.") { return true }
            // The map's legal link is drawn and sized by MapKit.
            if issue.auditType == .hitRegion && element.label == "Legal" { return true }
            return false
        }
    }
}
