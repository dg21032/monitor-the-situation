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
        var found: [String] = []
        try app.performAccessibilityAudit(for: .all) { (issue: XCUIAccessibilityAuditIssue) -> Bool in
            // Tiles and headline rows cut long text off by design. Opening one shows all of it.
            if issue.auditType == .textClipped { return true }
            // Nothing to fix without an element: the audit also samples text it has already scrolled past.
            guard let element = issue.element, element.exists else { return true }
            // Disabled controls are exempt from the contrast requirement. Covered or scrolled-away text has nothing to measure.
            if issue.auditType == .contrast && (!element.isEnabled || !element.isHittable) { return true }
            // Invisible buttons that carry the hardware keyboard shortcuts. VoiceOver skips them.
            if element.label == "Previous board" || element.label == "Next board" || element.label.hasPrefix("Board ") { return true }
            // The system draws and sizes these bar buttons.
            if ["Done", "Cancel"].contains(element.label) && (issue.auditType == .contrast || issue.auditType == .dynamicType) { return true }
            // The keyboard and its suggestion bar.
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists && element.frame.minY >= keyboard.frame.minY - 60 { return true }
            // System toolbar items keep their size and use the Large Content Viewer instead.
            if issue.auditType == .dynamicType && element.identifier.hasPrefix("toolbar.") { return true }
            // The map's legal link is drawn and sized by MapKit.
            if issue.auditType == .hitRegion && element.label == "Legal" { return true }
            found.append("\(issue.compactDescription): \(element.elementType.rawValue) '\(element.label.prefix(60))' id '\(element.identifier)' \(element.frame)")
            return true
        }
        XCTAssertTrue(found.isEmpty, found.joined(separator: " ## "))
    }
}
