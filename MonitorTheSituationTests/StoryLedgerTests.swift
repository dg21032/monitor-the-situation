import XCTest
@testable import MonitorTheSituation

final class StoryLedgerTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let boardID = UUID()

    private func item(_ id: String, _ outlet: String, hoursAgo: Double) -> SignalItem {
        SignalItem(id: id, kind: .article, title: "Title \(id)", sourceID: outlet, sourceName: outlet,
                   publishedAt: start.addingTimeInterval(-hoursAgo * 3600))
    }

    private func story(_ id: String, _ itemIDs: [String], outlets: [String] = ["NPR"], title: String = "Story",
                       status: DevelopmentStatus = .new) -> Development {
        Development(id: id, title: title, status: status, score: 10, sourceNames: outlets, itemIDs: itemIDs,
                    previousItemCount: 0, latestAt: start, keywords: [])
    }

    private func report(_ developments: [Development], hours: Double = 0) -> SitRep {
        let date = start.addingTimeInterval(hours * 3600)
        return SitRep(boardID: boardID, createdAt: date, windowStart: date, headline: "", assessment: "",
                      developments: developments, marketNotes: [], watchNext: [], newItemCount: 0,
                      sourceCount: 0, origin: .rules)
    }

    private func update(_ threads: [StoryThread], _ developments: [Development], hours: Double = 0,
                        items: [SignalItem] = []) -> [StoryThread] {
        StoryLedger.update(threads, with: report(developments, hours: hours), items: items)
    }

    func testAliasMatchKeepsTheThreadID() {
        let first = update([], [story("a", ["1", "2"])])
        let second = update(first, [story("b", ["1", "2"])], hours: 1)
        let third = update(second, [story("b", ["9"])], hours: 2)
        XCTAssertEqual(third.count, 1)
        XCTAssertEqual(third.first?.id, "a")
    }

    func testOverlapAddsAnAlias() {
        let first = update([], [story("a", ["1", "2", "3", "4"])])
        let second = update(first, [story("b", ["1", "2", "8", "9"])], hours: 1)
        XCTAssertEqual(second.count, 1)
        XCTAssertEqual(second.first?.aliases, ["a", "b"])
    }

    func testStoriesDoNotShareAThread() {
        let first = update([], [story("a", ["1", "2"])])
        let second = update(first, [story("a", ["1"]), story("b", ["2"])], hours: 1)
        XCTAssertEqual(second.count, 2)
        XCTAssertEqual(Set(second.map(\.id)), ["a", "b"])
    }

    func testUnchangedReportAddsNoPoint() {
        let first = update([], [story("a", ["1"], status: .steady)])
        let second = update(first, [story("a", ["1"], status: .steady)], hours: 1)
        XCTAssertEqual(second.first?.points.count, 1)
        XCTAssertEqual(second.first?.lastSeenAt, start.addingTimeInterval(3600))
        let third = update(second, [story("a", ["1"], outlets: ["NPR", "DW"], status: .steady)], hours: 2)
        XCTAssertEqual(third.first?.points.map(\.outletCount), [1, 2])
    }

    func testEarliestItemWinsAndEditionsMerge() {
        let items = [item("1", "NYT World", hoursAgo: 1), item("2", "NYT Business", hoursAgo: 5),
                     item("3", "NPR", hoursAgo: 3)]
        let first = update([], [story("a", ["1", "3"])], items: items)
        let second = update(first, [story("a", ["1", "2", "3"])], hours: 1, items: items)
        XCTAssertEqual(second.first?.outlets.map(\.name), ["NYT Business", "NPR"])
        XCTAssertEqual(second.first?.outlets.first?.title, "Title 2")
    }

    func testListsAreCapped() {
        var threads: [StoryThread] = []
        for number in 0..<130 {
            let outlets = number % 2 == 0 ? ["NPR"] : ["NPR", "DW"]
            threads = update(threads, [story("a", ["\(number)", "x", "y"], outlets: outlets, title: "T\(number)")],
                             hours: Double(number))
        }
        XCTAssertEqual(threads.count, 1)
        XCTAssertEqual(threads.first?.points.count, 120)
        XCTAssertEqual(threads.first?.points.first?.date, start)
        XCTAssertEqual(threads.first?.titles.count, 20)
        XCTAssertEqual(threads.first?.titles.last?.text, "T129")
        XCTAssertEqual(threads.first?.itemIDs.count, 120)
        XCTAssertEqual(threads.first?.itemIDs.contains("129"), true)
    }

    func testOldThreadsAreDroppedAndTheNewestSixtyKept() {
        let old = update([], [story("old", ["o"])])
        XCTAssertEqual(update(old, [], hours: 14 * 24).count, 1)
        XCTAssertEqual(update(old, [], hours: 14 * 24 + 1).count, 0)

        var threads: [StoryThread] = []
        for number in 0..<70 {
            threads = update(threads, [story("s\(number)", ["\(number)"])], hours: Double(number))
        }
        XCTAssertEqual(threads.count, 60)
        XCTAssertFalse(threads.contains { $0.id == "s9" })
        XCTAssertTrue(threads.contains { $0.id == "s10" })
    }

    func testReplayEqualsRepeatedUpdate() {
        let items = [item("1", "NPR", hoursAgo: 2), item("2", "DW", hoursAgo: 1)]
        let older = report([story("a", ["1"])])
        let newer = report([story("a", ["1", "2"], outlets: ["NPR", "DW"], status: .escalating)], hours: 1)
        let stepped = StoryLedger.update(StoryLedger.update([], with: older, items: items), with: newer, items: items)
        XCTAssertEqual(StoryLedger.replay([newer, older], items: items), stepped)
    }
}
