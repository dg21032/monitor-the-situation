import XCTest
@testable import MonitorTheSituation

final class AnalysisClustererTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ id: String, _ title: String, hoursAgo: Double = 1, kind: SignalKind = .article) -> SignalItem {
        SignalItem(id: id, kind: kind, title: title, sourceID: "s-\(id)", sourceName: "Outlet \(id)",
                   publishedAt: now.addingTimeInterval(-hoursAgo * 3600))
    }

    private func groups(_ items: [SignalItem]) -> [[String]] {
        StoryClusterer().cluster(items, now: now).clusters.map { $0.items.map(\.id).sorted() }
    }

    func testRewordedHeadlinesMerge() {
        let result = groups([item("a", "Tanker seized in Strait of Hormuz", hoursAgo: 2),
                             item("b", "Iran seizes tanker near Hormuz")])
        XCTAssertEqual(result, [["a", "b"]])
    }

    func testSharedSummaryMergesDifferentlyWordedTitles() {
        let lead = "Iranian commandos boarded a Marshall Islands tanker off the coast of Oman."
        var first = item("a", "Navy confirms overnight boarding", hoursAgo: 2)
        var second = item("b", "Crew of merchant ship detained")
        XCTAssertEqual(groups([first, second]), [["a"], ["b"]])
        first.summary = lead
        second.summary = lead
        XCTAssertEqual(groups([first, second]), [["a", "b"]])
    }

    func testSharedPlaceNameDoesNotMerge() {
        let result = groups([item("a", "Tanker seized in Strait of Hormuz", hoursAgo: 2),
                             item("b", "Oil prices jump as Hormuz tensions rattle traders")])
        XCTAssertEqual(result, [["a"], ["b"]])
    }

    func testDifferentActionsInSamePlaceStaySeparate() {
        let result = groups([item("a", "Tanker seized in Strait of Hormuz", hoursAgo: 3),
                             item("b", "Navy deploys minesweepers to Strait of Hormuz", hoursAgo: 2)])
        XCTAssertEqual(result, [["a"], ["b"]])
    }

    func testRateStoriesMergeAndUnrelatedStays() {
        let result = groups([item("a", "Fed holds interest rates steady", hoursAgo: 3),
                             item("b", "Fed keeps interest rates unchanged", hoursAgo: 2),
                             item("c", "Nvidia unveils new AI chip", hoursAgo: 1)])
        XCTAssertEqual(result, [["a", "b"], ["c"]])
    }

    func testHazardsStandAlone() {
        let result = groups([item("a", "M 5.1 earthquake near Hachinohe Japan", hoursAgo: 2, kind: .hazard),
                             item("b", "M 5.1 earthquake near Hachinohe Japan", kind: .hazard)])
        XCTAssertEqual(result, [["a"], ["b"]])
    }

    func testOldItemsAreLeftOut() {
        XCTAssertEqual(groups([item("a", "Boeing strike enters third week", hoursAgo: 60)]), [])
    }

    func testInputOrderDoesNotMatter() {
        let items = [item("a", "Tanker seized in Strait of Hormuz", hoursAgo: 4),
                     item("b", "Iran seizes tanker near Hormuz", hoursAgo: 3),
                     item("c", "Iranian forces seize oil tanker in Strait of Hormuz", hoursAgo: 2),
                     item("d", "Boeing strike enters third week", hoursAgo: 1)]
        XCTAssertEqual(groups(items), groups(Array(items.reversed())))
        XCTAssertEqual(groups(items), [["a", "b", "c"], ["d"]])
    }
}
