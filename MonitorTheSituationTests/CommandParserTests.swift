import XCTest
@testable import MonitorTheSituation

final class CommandParserTests: XCTestCase {
    private let favorites = BoardTemplates.favorites()
    private let markets = BoardTemplates.markets()
    private let hormuz = BoardTemplates.evolving(name: "Strait of Hormuz", query: "Strait of Hormuz")

    private var boards: [Board] { [favorites, markets, hormuz] }

    private func parse(_ text: String, boards: [Board]? = nil, stories: [CommandStory] = []) -> [CommandSuggestion] {
        let all = boards ?? self.boards
        let symbols = CommandParser.knownSymbols(boards: all, holdings: [], names: ["NVDA": "NVIDIA Corporation"])
        return CommandParser.suggestions(for: text, boards: all, currentBoardID: all.first?.id,
                                         symbols: symbols, stories: stories)
    }

    private func first(_ text: String) -> CommandAction? { parse(text).first?.action }

    private func module(_ kind: ModuleKind, on board: Board) -> CommandAction? {
        guard let found = board.modules.first(where: { $0.kind == kind }) else { return nil }
        return .openModule(boardID: board.id, moduleID: found.id)
    }

    func testBoardCodeAnyCase() {
        XCTAssertEqual(first("MKT"), .openBoard(markets.id))
        XCTAssertEqual(first("mkt"), .openBoard(markets.id))
    }

    func testWordInBoardNameThenFollow() {
        let result = parse("hormuz")
        XCTAssertEqual(result.first?.action, .openBoard(hormuz.id))
        XCTAssertEqual(result.last?.action, .follow("hormuz"))
    }

    func testSymbol() {
        XCTAssertEqual(first("nvda"), .company("NVDA"))
    }

    func testIndexByName() {
        XCTAssertEqual(first("s&p 500"), .company("^GSPC"))
    }

    func testFunctionInEitherOrder() {
        for text in ["NVDA FA", "FA NVDA", "NVDA filings", "filings nvda", "NVDA news", "NVDA DES", "NVDA CF"] {
            XCTAssertEqual(first(text), .company("NVDA"), text)
        }
    }

    func testUnknownTickerWithFunction() {
        XCTAssertEqual(first("tsla fa"), .company("TSLA"))
    }

    func testChartOpensExistingModule() {
        XCTAssertEqual(first("^GSPC GP"), module(.chart, on: markets))
    }

    func testChartWithoutModuleOpensCompany() {
        XCTAssertEqual(first("NVDA GP"), .company("NVDA"))
    }

    func testAlertEitherOrder() {
        XCTAssertEqual(first("alert NVDA"), .sheet(.alerts))
        XCTAssertEqual(first("NVDA alert"), .sheet(.alerts))
    }

    func testCompare() {
        XCTAssertEqual(first("NVDA vs AMD"), .compare(["NVDA", "AMD"]))
        XCTAssertEqual(first("compare nvda, amd and intc"), .compare(["NVDA", "AMD", "INTC"]))
    }

    func testFocus() {
        XCTAssertEqual(first("focus MKT"), .focusBoard(markets.id))
        XCTAssertEqual(first("focus"), .focusBoard(favorites.id))
    }

    func testFollowKeepsCase() {
        let result = parse("follow Red Sea shipping")
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.action, .follow("Red Sea shipping"))
    }

    func testPlainWords() {
        XCTAssertEqual(first("alerts"), .sheet(.alerts))
        XCTAssertEqual(first("themes"), .sheet(.themes))
        XCTAssertEqual(first("settings"), .sheet(.settings))
        XCTAssertEqual(first("overview"), .sheet(.overview))
        XCTAssertEqual(first("new board"), .sheet(.newBoard))
    }

    func testAliasesOpenModules() {
        XCTAssertEqual(first("WEI"), module(.world, on: markets))
        XCTAssertEqual(first("ECO"), module(.calendar, on: markets))
        XCTAssertEqual(first("calendar"), module(.calendar, on: markets))
        XCTAssertEqual(first("PORT"), module(.portfolio, on: favorites))
        XCTAssertEqual(first("ALRT"), .sheet(.alerts))
        XCTAssertEqual(first("TOP"), .brief(favorites.id))
    }

    func testMissingModuleIsAdded() {
        let result = parse("calendar", boards: [favorites])
        XCTAssertEqual(result.first?.action, .addModule(.calendar))
        XCTAssertEqual(result.first?.title, "Add economic calendar to Favorites")
    }

    func testPrefix() {
        XCTAssertEqual(first("sett"), .sheet(.settings))
        XCTAssertEqual(first("Mark"), .openBoard(markets.id))
    }

    func testBoardThenModuleWord() {
        XCTAssertEqual(first("MKT news"), module(.feed, on: markets))
    }

    func testAddToWatchlist() {
        XCTAssertEqual(first("add TSLA"), .addToWatchlist(symbol: "TSLA", boardID: favorites.id))
    }

    func testStory() {
        let story = CommandStory(boardID: hormuz.id, storyID: "a", title: "Tanker seized near Oman")
        let result = parse("tanker oman", stories: [story])
        XCTAssertEqual(result.first?.action, .story(boardID: hormuz.id, storyID: "a"))
    }

    func testUnrecognizedTextIsFollowed() {
        let result = parse("volcanic ash over Iceland")
        XCTAssertEqual(result.map(\.action), [.follow("volcanic ash over Iceland")])
    }

    func testNeverEmpty() {
        for text in ["", "   ", "?", "zzzzzzzz", "vs", "compare", "focus nothing"] {
            XCTAssertFalse(parse(text).isEmpty, text)
        }
    }

    func testDeterministicAndUnique() {
        let once = parse("a")
        XCTAssertEqual(once, parse("a"))
        XCTAssertEqual(Set(once.map(\.id)).count, once.count)
    }

    // MARK: Yields

    private func quote(_ price: Double, _ previous: Double) -> Quote {
        Quote(symbol: "^TNX", name: "10-year", price: price, previousClose: previous, asOf: .now)
    }

    func testYieldValueIsPercent() {
        XCTAssertEqual(WorldFormat.value(4.253, symbol: "^TNX", isYield: true), "4.25%")
    }

    func testYieldChangeIsBasisPoints() {
        XCTAssertEqual(WorldFormat.change(quote(4.28, 4.25), isYield: true), "+3.0 bp")
        XCTAssertEqual(WorldFormat.change(quote(4.225, 4.25), isYield: true), "-2.5 bp")
    }

    func testTinyYieldChangeHasNoSignOrColor() {
        let flat = quote(4.249999, 4.25)
        XCTAssertEqual(WorldFormat.change(flat, isYield: true), "0.0 bp")
        XCTAssertEqual(WorldFormat.direction(flat, isYield: true), 0)
    }
}
