import XCTest
@testable import MonitorTheSituation

final class WidgetFetcherTests: XCTestCase {
    private struct Feeds: FeedProviding {
        var found: [SignalItem] = []
        var fails = false
        func items(from source: FeedSource) async throws -> [SignalItem] {
            if fails { throw ServiceError.offline }
            return found
        }
        func search(_ query: String) async throws -> [SignalItem] {
            if fails { throw ServiceError.badStatus(429) }
            return found
        }
    }
    private struct Market: QuoteProviding {
        func quote(symbol: String, range: ChartRange) async throws -> Quote {
            guard symbol == "AAA" else { throw ServiceError.noData }
            return Quote(symbol: symbol, name: symbol, price: 101, previousClose: 100, asOf: .now)
        }
    }
    private struct Hazards: HazardProviding {
        func hazards() async throws -> [SignalItem] { [] }
    }
    private struct Ships: VesselProviding {
        func vessels(in region: TrafficRegion) async throws -> VesselReport {
            let ship = Vessel(id: "1", name: "TEST", kind: .tanker, latitude: region.latitude, longitude: region.longitude, speedKnots: 10, course: 90,
                              destination: "", lengthMeters: nil, draughtMeters: nil, flag: "", status: "", seenAt: .now)
            return VesselReport(vessels: [ship], credits: [])
        }
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func board() -> Board {
        var notes = Module(title: "Notes", kind: .notes)
        notes.config.note = "private"
        var topic = Module(title: "Topic", kind: .situation)
        topic.config.query = "tanker"
        var prices = Module(title: "Prices", kind: .watchlist)
        prices.config.symbols = ["AAA", "BBB"]
        return Board(name: "Test", code: "TST", symbol: "ferry", kind: .standing, modules: [notes, topic, prices, Module(title: "Holdings", kind: .portfolio)])
    }

    private func entry(_ board: Board) -> WidgetBook.Entry {
        WidgetBook.Entry(id: board.id, name: "Test", code: "TST", updatedAt: now.addingTimeInterval(-7200), headline: "Old headline", newCount: 1, stories: [],
                         figures: [WidgetBook.Figure(name: "BBB", value: "5.00", change: "+0.00%", direction: 0)], note: "")
    }

    private var item: SignalItem {
        SignalItem(id: "a", kind: .article, title: "Tanker convoy clears the strait under escort", sourceID: "x", sourceName: "Outlet",
                   publishedAt: now.addingTimeInterval(-600))
    }

    private func fetcher(_ feeds: Feeds) -> WidgetFetcher {
        WidgetFetcher(feeds: feeds, market: Market(), hazards: Hazards(), vessels: Ships())
    }

    func testARecipeHoldsNoNotesOrHoldings() throws {
        let recipe = WidgetRecipe(board: board(), sources: [], previous: nil)
        XCTAssertEqual(recipe.board.modules.map(\.kind), [.situation, .watchlist])
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(recipe), as: UTF8.self).contains("private"))
    }

    func testAWidgetLoadsStoriesAndPricesByItself() async {
        let board = board()
        let result = await fetcher(Feeds(found: [item])).load(WidgetRecipe(board: board, sources: [], previous: nil), onto: entry(board), now: now)
        XCTAssertEqual(result.entry.updatedAt, now)
        XCTAssertEqual(result.entry.stories.first?.title, item.title)
        XCTAssertEqual(result.entry.figures.map(\.name), ["AAA", "BBB"], "A price that didn't load keeps its earlier figure")
        XCTAssertEqual(result.recipe.previous?.developments.count, 1)
    }

    func testAFailedSearchKeepsTheOldStoriesAndTheirTime() async {
        let board = board()
        let before = entry(board)
        let result = await fetcher(Feeds(fails: true)).load(WidgetRecipe(board: board, sources: [], previous: nil), onto: before, now: now)
        XCTAssertEqual(result.entry.headline, "Old headline")
        XCTAssertEqual(result.entry.updatedAt, before.updatedAt)
        XCTAssertEqual(result.entry.problem, "Source busy")
    }

    func testOutletsThisEditionLacksNeverEmptyAWidget() async {
        var board = Board(name: "Test", code: "TST", symbol: "star", kind: .standing, modules: [Module(title: "News", kind: .feed)])
        board.modules[0].config.sourceIDs = ["an-outlet-that-is-gone"]
        var before = entry(board)
        before.stories = [WidgetBook.Story(title: "Kept", status: "New", outlets: 1, isMoving: true)]
        let recipe = WidgetRecipe(board: board, sources: SourceCatalog.builtIn, previous: nil)
        let result = await fetcher(Feeds()).load(recipe, onto: before, now: now)
        XCTAssertEqual(result.entry, before)
    }

    func testABusySearchCostsOnlyItsOwnStories() async {
        struct Quakes: HazardProviding {
            func hazards() async throws -> [SignalItem] {
                [SignalItem(id: "q", kind: .hazard, title: "M 6.1 earthquake, 40 km south of Hualien", sourceID: "usgs", sourceName: "USGS",
                            publishedAt: Date(timeIntervalSince1970: 1_799_999_000), latitude: 23, longitude: 121, magnitude: 6.1)]
            }
        }
        var board = board()
        board.modules.append(Module(title: "Map", kind: .hazards))
        var before = entry(board)
        before.stories = [WidgetBook.Story(title: "Kept", status: "New", outlets: 1, isMoving: true)]
        let fetcher = WidgetFetcher(feeds: Feeds(fails: true), market: Market(), hazards: Quakes(), vessels: Ships())
        let result = await fetcher.load(WidgetRecipe(board: board, sources: [], previous: nil), onto: before, now: now)
        XCTAssertEqual(result.entry.stories.count, 2)
        XCTAssertEqual(result.entry.stories.last?.title, "Kept")
        XCTAssertNil(result.entry.problem)
        XCTAssertEqual(result.entry.updatedAt, now)
        XCTAssertNil(result.recipe.previous, "Half a board is no baseline")
    }

    func testAQuietSpellKeepsTheLastStories() async {
        let board = board()
        var before = entry(board)
        before.stories = [WidgetBook.Story(title: "Kept", status: "New", outlets: 1, isMoving: true)]
        let result = await fetcher(Feeds(found: [])).load(WidgetRecipe(board: board, sources: [], previous: nil), onto: before, now: now)
        XCTAssertEqual(result.entry.headline, "Old headline")
        XCTAssertEqual(result.entry.stories, before.stories)
        XCTAssertEqual(result.entry.updatedAt, now, "The check itself worked")
    }

    func testAShipBoardCountsTankers() async {
        var board = board()
        board.modules.append(Module(title: "Ships", kind: .traffic))
        let result = await fetcher(Feeds(found: [item])).load(WidgetRecipe(board: board, sources: [], previous: nil), onto: entry(board), now: now)
        XCTAssertEqual(result.entry.note, "1 tanker, 1 moving: 1 heading east, 0 west.")
        XCTAssertEqual(result.entry.shipsAt, now)
    }
}
