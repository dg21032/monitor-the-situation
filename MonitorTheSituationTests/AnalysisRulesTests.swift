import XCTest
@testable import MonitorTheSituation

final class AnalysisRulesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let board = Board(name: "Test", code: "TST", symbol: "scope", kind: .standing, modules: [])

    private func item(_ id: String, _ outlet: String, _ title: String, hoursAgo: Double) -> SignalItem {
        SignalItem(id: id, kind: .article, title: title, sourceID: outlet, sourceName: outlet,
                   publishedAt: start.addingTimeInterval(-hoursAgo * 3600))
    }

    private var firstItems: [SignalItem] {
        [item("a1", "BBC World", "Tanker seized in Strait of Hormuz", hoursAgo: 2),
         item("b1", "NPR", "Fed holds interest rates steady", hoursAgo: 3),
         item("b2", "BBC World", "Fed keeps interest rates unchanged", hoursAgo: 4),
         item("c1", "CNBC", "Boeing strike enters third week", hoursAgo: 10)]
    }

    private var laterItems: [SignalItem] {
        [item("a2", "NYT World", "Iran seizes tanker near Hormuz", hoursAgo: -0.5),
         item("a3", "The Guardian", "Iranian forces seize oil tanker in Strait of Hormuz", hoursAgo: -0.6),
         item("d1", "SpaceNews", "SpaceX launches 23 Starlink satellites", hoursAgo: -0.7)]
    }

    private func input(_ items: [SignalItem], new: [String], previous: SitRep?, now: Date,
                       quotes: [Quote] = [], positions: [Position] = []) -> AnalysisInput {
        AnalysisInput(board: board, items: items, newItemIDs: Set(new), sources: [], quotes: quotes,
                      positions: positions, previous: previous, now: now)
    }

    private func firstReport() -> SitRep {
        RulesAnalyzer().analyze(input(firstItems, new: firstItems.map(\.id), previous: nil, now: start))
    }

    private func development(_ report: SitRep, containing id: String) -> Development? {
        report.developments.first { $0.itemIDs.contains(id) }
    }

    func testFirstReportNamesTheTopStory() {
        let report = firstReport()
        XCTAssertEqual(report.developments.count, 3)
        XCTAssertTrue(report.developments.allSatisfy { $0.status == .new })
        XCTAssertTrue(report.headline.hasPrefix("Top story:"))
        XCTAssertEqual(report.sourceCount, 3)
    }

    func testStatusTransitionsKeepIDs() {
        let first = firstReport()
        let second = RulesAnalyzer().analyze(input(firstItems + laterItems, new: laterItems.map(\.id),
                                                   previous: first, now: start.addingTimeInterval(3600)))
        XCTAssertEqual(development(second, containing: "a1")?.status, .escalating)
        XCTAssertEqual(development(second, containing: "a1")?.id, development(first, containing: "a1")?.id)
        XCTAssertEqual(development(second, containing: "a1")?.previousItemCount, 1)
        XCTAssertEqual(development(second, containing: "b1")?.status, .steady)
        XCTAssertEqual(development(second, containing: "b1")?.id, development(first, containing: "b1")?.id)
        XCTAssertEqual(development(second, containing: "c1")?.status, .fading)
        XCTAssertEqual(development(second, containing: "d1")?.status, .new)
        XCTAssertEqual(second.developments.first?.itemIDs.count, 3)
        XCTAssertEqual(second.windowStart, first.createdAt)
    }

    func testUnmatchedStoryMixingOldAndNewIsEscalating() {
        let first = firstReport()
        let older = item("s1", "SpaceNews", "SpaceX launches Starlink satellites from Florida", hoursAgo: 5)
        let newer = item("s2", "Ars Technica", "Starlink satellites reach orbit after SpaceX launch", hoursAgo: -0.5)
        let second = RulesAnalyzer().analyze(input(firstItems + [older, newer], new: ["s2"],
                                                   previous: first, now: start.addingTimeInterval(3600)))
        XCTAssertEqual(development(second, containing: "s2")?.itemIDs.count, 2)
        XCTAssertEqual(development(second, containing: "s2")?.status, .escalating)
    }

    func testShuffledInputGivesSameReport() {
        let items = firstItems + laterItems
        let now = start.addingTimeInterval(3600)
        let one = RulesAnalyzer().analyze(input(items, new: [], previous: nil, now: now))
        let two = RulesAnalyzer().analyze(input(Array(items.reversed()), new: [], previous: nil, now: now))
        XCTAssertEqual(one.developments, two.developments)
        XCTAssertEqual(one.headline, two.headline)
        XCTAssertEqual(one.assessment, two.assessment)
        XCTAssertEqual(one.watchNext, two.watchNext)
    }

    func testMarketNotes() {
        let quotes = [Quote(symbol: "AAPL", name: "Apple Inc.", price: 103, previousClose: 100, asOf: start),
                      Quote(symbol: "NVDA", name: "NVIDIA Corporation", price: 96, previousClose: 100, asOf: start)]
        let items = [item("n1", "The Verge", "Nvidia shares slide on China export curbs", hoursAgo: 1)]
        let report = RulesAnalyzer().analyze(input(items, new: ["n1"], previous: nil, now: start, quotes: quotes,
                                                   positions: [Position(symbol: "NVDA", quantity: 10, costBasis: 50)]))
        XCTAssertEqual(report.marketNotes.count, 4)
        XCTAssertEqual(report.marketNotes.first, "NVDA is down 4.0% on the day.")
        XCTAssertTrue(report.marketNotes[2].contains("$40.00"))
        XCTAssertTrue(report.marketNotes[2].contains("-4.0%"))
        XCTAssertTrue(report.marketNotes[3].contains("The Verge"))
        XCTAssertTrue(report.watchNext.contains { $0.hasPrefix("AAPL is up 3.0%") })
    }

    func testShortTickersAreNotMatchedAsWords() {
        XCTAssertFalse(RulesAnalyzer.mentions("Oil rallies ON supply news", symbol: "ON", name: "ON Semiconductor Corporation"))
        XCTAssertFalse(RulesAnalyzer.mentions("An apple a day", symbol: "AAPL", name: "Apple Inc."))
        XCTAssertTrue(RulesAnalyzer.mentions("AAPL climbs", symbol: "AAPL", name: "Apple Inc."))
    }

    func testEmptyBoardSaysSo() {
        let report = RulesAnalyzer().analyze(input([], new: [], previous: nil, now: start))
        XCTAssertEqual(report.headline, "Nothing to report yet.")
        XCTAssertTrue(report.developments.isEmpty)
        XCTAssertFalse(report.assessment.isEmpty)
    }

    func testCopyHasNoEmDash() {
        let items = [item("e1", "BBC World", "Talks collapse \u{2014} ministers leave early", hoursAgo: 1)]
        let report = RulesAnalyzer().analyze(input(items, new: ["e1"], previous: nil, now: start))
        let copy = [report.headline, report.assessment] + report.watchNext + report.marketNotes + report.developments.map(\.title)
        XCTAssertFalse(copy.contains { $0.contains("\u{2014}") })
        XCTAssertTrue(report.assessment.contains("Only BBC World"))
    }
}
