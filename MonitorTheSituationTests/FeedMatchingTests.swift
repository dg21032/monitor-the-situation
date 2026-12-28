import XCTest
@testable import MonitorTheSituation

final class FeedMatchingTests: XCTestCase {
    private func matches(_ title: String, _ term: String) -> Bool {
        FeedStore.matches(SignalItem(id: "a", kind: .article, title: title, sourceID: "s", sourceName: "S", publishedAt: .now), [term])
    }

    func testTermsMatchWholeWords() {
        XCTAssertFalse(matches("New software moves toward release", "war"))
        XCTAssertTrue(matches("War talks resume", "war"))
        XCTAssertFalse(matches("Officials said rain is likely", "AI"))
        XCTAssertTrue(matches("AI chips are scarce", "ai"))
    }

    func testCommonEndingsMatch() {
        XCTAssertTrue(matches("Iranian tankers leave port", "iran tanker"))
        XCTAssertTrue(matches("Tankers wait near the Strait of Hormuz", "strait of hormuz"))
        XCTAssertFalse(matches("Tankers wait near the strait", "strait of hormuz"))
    }
}
