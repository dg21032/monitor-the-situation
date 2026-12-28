import XCTest
@testable import MonitorTheSituation

private final class FakeCenter: AlertNotifying, @unchecked Sendable {
    var status = AlertPermission.allowed
    var posted: [AlertNotice] = []
    var requests = 0

    func permission() async -> AlertPermission { status }
    func requestPermission() async -> Bool {
        requests += 1
        status = .allowed
        return true
    }
    func post(_ notice: AlertNotice) async { posted.append(notice) }
}

private struct StillMarket: QuoteProviding {
    func quote(symbol: String, range: ChartRange) async throws -> Quote {
        let now = Date.now
        return Quote(symbol: symbol, name: symbol, price: 120, previousClose: 100,
                     points: [PricePoint(date: now, value: 120)], asOf: now)
    }
}

private struct NoFeeds: FeedProviding {
    func items(from source: FeedSource) async throws -> [SignalItem] { [] }
    func search(_ query: String) async throws -> [SignalItem] { [] }
}

private struct NoHazards: HazardProviding {
    func hazards() async throws -> [SignalItem] { [] }
}

private struct NoVolume: VolumeProviding {
    func volume(for query: String) async throws -> [VolumePoint] { [] }
}

private struct SameWriter: SitRepWriting {
    func rewrite(_ report: SitRep, items: [SignalItem], previous: SitRep?) async -> SitRep { report }
}

@MainActor
final class AlertStoreTests: XCTestCase {
    private let center = FakeCenter()

    private func makeDisk() -> DiskStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "alerts-" + UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return DiskStore(folder: folder)
    }

    private func makeFeed(_ disk: DiskStore) -> FeedStore {
        FeedStore(feeds: NoFeeds(), market: StillMarket(), hazards: NoHazards(), coverage: NoVolume(),
                  analyzer: RulesAnalyzer(), writer: SameWriter(), library: LibraryStore(store: disk), disk: disk)
    }

    private func priceRule(_ limit: Double) -> AlertRule {
        AlertRule(condition: .priceAbove(symbol: "AAPL", price: limit), createdAt: Date.now.addingTimeInterval(-60))
    }

    func testHitIsSavedPostedAndNotRepeated() async {
        let disk = makeDisk()
        let feed = makeFeed(disk)
        let store = AlertStore(notifier: center, disk: disk)
        let boardID = UUID()
        store.boardHolding = { (_: String) -> UUID? in boardID }
        let rule = priceRule(110)
        store.add(rule)
        await store.evaluate(board: nil, feed: feed)
        await store.evaluate(board: nil, feed: feed)
        XCTAssertEqual(store.hits.count, 1)
        XCTAssertEqual(store.unreadCount, 1)
        XCTAssertEqual(center.posted.count, 1)
        XCTAssertEqual(center.posted.first?.boardID, boardID)
        XCTAssertEqual(center.posted.first?.threadID, "alert-\(rule.id.uuidString)")

        let reopened = AlertStore(notifier: center, disk: disk)
        XCTAssertEqual(reopened.rules.map(\.id), [rule.id])
        XCTAssertEqual(reopened.unreadCount, 1)
        await reopened.evaluate(board: nil, feed: feed)
        XCTAssertEqual(reopened.hits.count, 1)
        reopened.markRead()
        XCTAssertEqual(reopened.unreadCount, 0)
    }

    func testAtMostFiveNoticesPerPass() async {
        let disk = makeDisk()
        let store = AlertStore(notifier: center, disk: disk)
        for limit in 1...7 { store.add(priceRule(Double(limit))) }
        await store.evaluate(board: nil, feed: makeFeed(disk))
        XCTAssertEqual(store.hits.count, 7)
        XCTAssertEqual(center.posted.count, 5)
    }

    func testNoPermissionMeansNoNoticeAndNoRequest() async {
        center.status = .notAsked
        let disk = makeDisk()
        let store = AlertStore(notifier: center, disk: disk)
        store.add(priceRule(110))
        await store.evaluate(board: nil, feed: makeFeed(disk))
        XCTAssertEqual(store.hits.count, 1)
        XCTAssertTrue(center.posted.isEmpty)
        XCTAssertEqual(center.requests, 0)
    }

    func testUpdateAndDelete() {
        let store = AlertStore(notifier: center, disk: makeDisk())
        var rule = priceRule(110)
        store.add(rule)
        rule.condition = .priceAbove(symbol: "AAPL", price: 130)
        store.update(rule)
        XCTAssertEqual(store.rules.first?.condition, rule.condition)
        XCTAssertGreaterThan(store.rules.first?.createdAt ?? .distantPast, rule.createdAt)
        store.delete(rule.id)
        XCTAssertTrue(store.rules.isEmpty)
    }

    func testBoardsWithRulesComeFirst() {
        let store = AlertStore(notifier: center, disk: makeDisk())
        let boards = ["A", "B", "C"].map { Board(name: $0, code: $0, symbol: "scope", kind: .standing, modules: []) }
        store.add(AlertRule(condition: .mention(boardID: boards[2].id, term: "oil")))
        XCTAssertEqual(store.boardsToCheck(boards, selected: boards[1].id).map(\.name), ["C", "B"])
        store.add(AlertRule(condition: .storyReach(boardID: nil, outlets: 3)))
        XCTAssertEqual(store.boardsToCheck(boards, selected: boards[1].id).map(\.name), ["C", "B", "A"])
    }
}
