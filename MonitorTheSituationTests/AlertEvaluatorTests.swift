import XCTest
@testable import MonitorTheSituation

final class AlertEvaluatorTests: XCTestCase {
    private let board = Board(name: "Test", code: "TST", symbol: "scope", kind: .standing, modules: [])

    /// A time in New York. 4 January 2027 is a Monday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        let parts = DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? .distantPast
    }

    private func rule(_ condition: AlertRule.Condition) -> AlertRule {
        AlertRule(condition: condition, createdAt: date(4, 9))
    }

    private func quote(_ price: Double, at: Date, previous: Double = 100) -> Quote {
        Quote(symbol: "AAPL", name: "Apple", price: price, previousClose: previous, asOf: at)
    }

    private func run(_ rule: AlertRule, _ quote: Quote, _ memory: AlertMemory) -> AlertEvaluator.Output {
        AlertEvaluator.evaluate(AlertEvaluator.Input(rules: [rule], quotes: ["AAPL": quote]), memory: memory)
    }

    private func item(_ id: String, _ title: String, at: Date) -> SignalItem {
        SignalItem(id: id, kind: .article, title: title, sourceID: "s", sourceName: "S", publishedAt: at)
    }

    private func wordInput(_ rule: AlertRule, _ items: [SignalItem], first: Bool = false) -> AlertEvaluator.Input {
        AlertEvaluator.Input(rules: [rule], quotes: [:], board: board, items: items,
                             newItemIDs: Set(items.map(\.id)), isFirstLoad: first)
    }

    func testPriceAboveFiresOnceAndRearms() {
        let above = rule(.priceAbove(symbol: "AAPL", price: 110))
        var output = run(above, quote(105, at: date(4, 10)), AlertMemory())
        XCTAssertTrue(output.hits.isEmpty)
        output = run(above, quote(111, at: date(4, 11)), output.memory)
        XCTAssertEqual(output.hits.count, 1)
        output = run(above, quote(115, at: date(4, 12)), output.memory)
        XCTAssertTrue(output.hits.isEmpty)
        output = run(above, quote(110, at: date(4, 13)), output.memory)
        output = run(above, quote(112, at: date(4, 14)), output.memory)
        XCTAssertTrue(output.hits.isEmpty)
        output = run(above, quote(108, at: date(4, 14, 30)), output.memory)
        output = run(above, quote(112, at: date(4, 15)), output.memory)
        XCTAssertEqual(output.hits.count, 1)
    }

    func testPriceBelowFiresOnceAndRearms() {
        let below = rule(.priceBelow(symbol: "AAPL", price: 90))
        var output = run(below, quote(89, at: date(4, 10)), AlertMemory())
        XCTAssertEqual(output.hits.count, 1)
        output = run(below, quote(88, at: date(4, 11)), output.memory)
        XCTAssertTrue(output.hits.isEmpty)
        output = run(below, quote(95, at: date(4, 12)), output.memory)
        output = run(below, quote(85, at: date(4, 13)), output.memory)
        XCTAssertEqual(output.hits.count, 1)
    }

    func testDayMoveOncePerNewYorkDay() {
        let move = rule(.dayMove(symbol: "AAPL", percent: 3))
        XCTAssertTrue(run(move, quote(102, at: date(4, 10)), AlertMemory()).hits.isEmpty)
        var output = run(move, quote(96, at: date(4, 10)), AlertMemory())
        XCTAssertEqual(output.hits.count, 1)
        // Already the next day in UTC, still Monday in New York.
        output = run(move, quote(95, at: date(4, 23, 30)), output.memory)
        XCTAssertTrue(output.hits.isEmpty)
        output = run(move, quote(105, at: date(5, 10)), output.memory)
        XCTAssertEqual(output.hits.count, 1)
    }

    func testWeekendQuoteCountsAsFriday() {
        let move = rule(.dayMove(symbol: "AAPL", percent: 3))
        var output = run(move, quote(105, at: date(8, 15)), AlertMemory())
        XCTAssertEqual(output.hits.count, 1)
        output = run(move, quote(105, at: date(9, 12)), output.memory)
        XCTAssertTrue(output.hits.isEmpty)
    }

    func testPriceOlderThanRuleDoesNotFire() {
        let above = rule(.priceAbove(symbol: "AAPL", price: 110))
        XCTAssertTrue(run(above, quote(120, at: date(4, 8)), AlertMemory()).hits.isEmpty)
        var charted = quote(120, at: date(4, 10))
        charted.points = [PricePoint(date: date(1, 16), value: 120)]
        XCTAssertTrue(run(above, charted, AlertMemory()).hits.isEmpty)
    }

    func testRuleThatIsOffDoesNotFire() {
        var above = rule(.priceAbove(symbol: "AAPL", price: 110))
        above.isOn = false
        XCTAssertTrue(run(above, quote(120, at: date(4, 10)), AlertMemory()).hits.isEmpty)
    }

    func testMentionsCombineAndFireOncePerItem() {
        let word = rule(.mention(boardID: nil, term: "tanker"))
        let items = [item("1", "Tanker seized", at: date(4, 10)), item("2", "Two tankers held", at: date(4, 10)),
                     item("3", "Fed holds rates", at: date(4, 10)), item("4", "Old tanker story", at: date(3, 10))]
        let output = AlertEvaluator.evaluate(wordInput(word, items), memory: AlertMemory())
        XCTAssertEqual(output.hits.count, 1)
        XCTAssertEqual(output.hits.first?.title, "2 new stories mention tanker")
        XCTAssertTrue(AlertEvaluator.evaluate(wordInput(word, items), memory: output.memory).hits.isEmpty)
    }

    func testFirstLoadAndOtherBoardStayQuiet() {
        let items = [item("1", "Tanker seized", at: date(4, 10))]
        let word = rule(.mention(boardID: nil, term: "tanker"))
        XCTAssertTrue(AlertEvaluator.evaluate(wordInput(word, items, first: true), memory: AlertMemory()).hits.isEmpty)
        let elsewhere = rule(.mention(boardID: UUID(), term: "tanker"))
        XCTAssertTrue(AlertEvaluator.evaluate(wordInput(elsewhere, items), memory: AlertMemory()).hits.isEmpty)
    }

    func testStoryReachOncePerStory() {
        let reach = rule(.storyReach(boardID: board.id, outlets: 3))
        func development(_ id: String, _ outlets: [String]) -> Development {
            Development(id: id, title: id, status: .new, score: 50, sourceNames: outlets, itemIDs: [],
                        previousItemCount: 0, latestAt: date(4, 10), keywords: [])
        }
        let report = SitRep(boardID: board.id, createdAt: date(4, 10), windowStart: date(3, 10), headline: "",
                            assessment: "", developments: [development("big", ["a", "b", "c"]), development("small", ["a"])],
                            marketNotes: [], watchNext: [], newItemCount: 1, sourceCount: 3, origin: .rules)
        let input = AlertEvaluator.Input(rules: [reach], quotes: [:], board: board, report: report)
        let output = AlertEvaluator.evaluate(input, memory: AlertMemory())
        XCTAssertEqual(output.hits.map(\.title), ["big"])
        XCTAssertTrue(AlertEvaluator.evaluate(input, memory: output.memory).hits.isEmpty)
        var first = input
        first.isFirstLoad = true
        XCTAssertTrue(AlertEvaluator.evaluate(first, memory: AlertMemory()).hits.isEmpty)
    }

    func testDraftValidation() {
        var draft = AlertDraft()
        XCTAssertNil(draft.condition)
        draft.symbol = " aapl "
        draft.number = "0"
        XCTAssertNil(draft.condition)
        XCTAssertEqual(AlertDraft.value("1,250.5", locale: Locale(identifier: "en_US")), 1250.5)
        XCTAssertEqual(AlertDraft.value("12,5", locale: Locale(identifier: "de_DE")), 12.5)
        draft.number = "200"
        XCTAssertEqual(draft.condition, .priceAbove(symbol: "AAPL", price: 200))
    }
}
