import XCTest
@testable import MonitorTheSituation

/// Set `fails` or `onFetch` only between refreshes.
private final class FakeFeeds: FeedProviding, @unchecked Sendable {
    var fails = false
    var onFetch: (@Sendable () async -> Void)?
    let result: [SignalItem]

    init(result: [SignalItem]) { self.result = result }

    func items(from source: FeedSource) async throws -> [SignalItem] {
        await onFetch?()
        if fails { throw ServiceError.offline }
        return result
    }

    func search(_ query: String) async throws -> [SignalItem] {
        if fails { throw ServiceError.offline }
        return result
    }
}

private struct FakeMarket: QuoteProviding {
    func quote(symbol: String, range: ChartRange) async throws -> Quote {
        Quote(symbol: symbol, name: symbol, price: 10, previousClose: 9, asOf: .now)
    }
}

private struct FailingHazards: HazardProviding {
    func hazards() async throws -> [SignalItem] { throw ServiceError.offline }
}

private struct FakeVolume: VolumeProviding {
    func volume(for query: String) async throws -> [VolumePoint] { [] }
}

/// Called on one task at a time.
private final class CountingVolume: VolumeProviding, @unchecked Sendable {
    var count = 0
    func volume(for query: String) async throws -> [VolumePoint] {
        count += 1
        throw ServiceError.badStatus(429)
    }
}

private struct PlainWriter: SitRepWriting {
    func rewrite(_ report: SitRep, items: [SignalItem], previous: SitRep?) async -> SitRep { report }
}

@MainActor
final class FeedStoreTests: XCTestCase {
    private let feeds = FakeFeeds(result: [
        SignalItem(id: "1", kind: .article, title: "Tanker seized in Strait of Hormuz", sourceID: "bbc-world",
                   sourceName: "BBC World", publishedAt: Date.now.addingTimeInterval(-3600))
    ])

    private func makeDisk() -> DiskStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mts-" + UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return DiskStore(folder: folder)
    }

    private func makeStore(_ disk: DiskStore) -> FeedStore {
        FeedStore(feeds: feeds, market: FakeMarket(), hazards: FailingHazards(), coverage: FakeVolume(),
                  analyzer: RulesAnalyzer(), writer: PlainWriter(), library: LibraryStore(store: disk), disk: disk)
    }

    private func board(_ modules: [Module]) -> Board {
        Board(name: "Test", code: "TST", symbol: "scope", kind: .standing, modules: modules)
    }

    private var newsModule: Module {
        Module(title: "News", kind: .feed, config: ModuleConfig(sourceIDs: ["bbc-world"]))
    }

    private var hazardModule: Module { Module(title: "Hazards", kind: .hazards) }

    func testRefusedCoverageIsNotAskedAgainSoon() async {
        let coverage = CountingVolume()
        let disk = makeDisk()
        let module = Module(title: "Volume", kind: .volume, config: ModuleConfig(query: "wildfire"))
        for _ in 0..<2 {
            // The second store stands for a new launch.
            let store = FeedStore(feeds: feeds, market: FakeMarket(), hazards: FailingHazards(), coverage: coverage,
                                  analyzer: RulesAnalyzer(), writer: PlainWriter(), library: LibraryStore(store: disk), disk: disk)
            store.volumeSpacing = .zero
            await store.refresh(board([module]))
            await store.refresh(board([module]))
            for _ in 0..<50 where coverage.count == 0 { try? await Task.sleep(for: .milliseconds(20)) }
            try? await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(coverage.count, 1)

        let other = Module(title: "Volume", kind: .volume, config: ModuleConfig(query: "flood"))
        let store = FeedStore(feeds: feeds, market: FakeMarket(), hazards: FailingHazards(), coverage: coverage,
                              analyzer: RulesAnalyzer(), writer: PlainWriter(), library: LibraryStore(store: makeDisk()), disk: makeDisk())
        store.volumeSpacing = .zero
        await store.refresh(board([module, other]))
        for _ in 0..<50 where store.moduleErrors.count < 2 { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(store.moduleErrors.count, 2)
        XCTAssertEqual(coverage.count, 2, "One refusal holds back the second query")
    }

    func testAllLoadsFailingLeavesNoRefreshDate() async {
        let store = makeStore(makeDisk())
        let test = board([newsModule, hazardModule])
        feeds.fails = true
        await store.refresh(test)
        XCTAssertNil(store.state(test.id).refreshedAt)
        XCTAssertFalse(store.isStale(test))
        XCTAssertTrue(store.isStale(test, now: Date.now.addingTimeInterval(600)))

        feeds.fails = false
        await store.refresh(test)
        XCTAssertNotNil(store.state(test.id).refreshedAt)
    }

    func testOneSuccessSetsRefreshDate() async {
        let store = makeStore(makeDisk())
        let test = board([newsModule, hazardModule])
        await store.refresh(test)
        XCTAssertNotNil(store.state(test.id).refreshedAt)
        XCTAssertEqual(store.threads[test.id]?.count, 1)
        let id = store.latestReport(test.id)?.developments.first?.id ?? ""
        XCTAssertNotNil(store.thread(id, on: test.id))
    }

    func testBoardWithNothingToFetchCountsAsRefreshed() async {
        let store = makeStore(makeDisk())
        let test = board([Module(title: "Notes", kind: .notes)])
        await store.refresh(test)
        XCTAssertNotNil(store.state(test.id).refreshedAt)
    }

    func testPricesCoverBoardSymbols() async {
        let store = makeStore(makeDisk())
        let test = board([Module(title: "Chart", kind: .chart, config: ModuleConfig(symbols: ["SPY"]))])
        await store.refresh(test)
        XCTAssertEqual(store.prices(for: test), ["SPY": 10])
    }

    func testMissingThreadsFileIsReplayedFromReports() async {
        let disk = makeDisk()
        let test = board([newsModule])
        let first = makeStore(disk)
        await first.refresh(test)
        disk.remove("threads-\(test.id.uuidString)")

        let second = makeStore(disk)
        second.loadFromDisk([test])
        XCTAssertEqual(second.threads[test.id]?.map(\.id), first.threads[test.id]?.map(\.id))
        XCTAssertEqual(second.threads[test.id]?.count, 1)
    }

    func testForgetRemovesFiles() async {
        let disk = makeDisk()
        let store = makeStore(disk)
        let test = board([newsModule])
        await store.refresh(test)
        store.forget(test.id)

        let state: FeedStore.BoardState? = disk.load("board-\(test.id.uuidString)")
        let threads: [StoryThread]? = disk.load("threads-\(test.id.uuidString)")
        XCTAssertNil(state)
        XCTAssertNil(threads)
        XCTAssertNil(store.threads[test.id])
    }

    func testForgetDuringARefreshSavesNothing() async {
        let disk = makeDisk()
        let store = makeStore(disk)
        let test = board([newsModule])
        let id = test.id
        feeds.onFetch = { await store.forget(id) }
        await store.refresh(test)
        feeds.onFetch = nil

        let state: FeedStore.BoardState? = disk.load("board-\(id.uuidString)")
        XCTAssertNil(state)
        XCTAssertNil(store.threads[id])
    }
}
