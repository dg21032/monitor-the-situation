import XCTest
@testable import MonitorTheSituation

final class OpenSourceTests: XCTestCase {
    private let rates = """
    <?xml version="1.0"?><gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01" xmlns="http://www.ecb.int/vocabulary/2002-08-01/eurofxref"><Cube>
    <Cube time="2026-12-28"><Cube currency="USD" rate="1.10"/><Cube currency="JPY" rate="165"/></Cube>
    <Cube time="2026-12-24"><Cube currency="USD" rate="1.00"/><Cube currency="JPY" rate="160"/></Cube></Cube></gesmes:Envelope>
    """

    func testCurrencyCrosses() throws {
        let days = try OpenMarketClient.decodeRates(Data(rates.utf8))
        XCTAssertEqual(days.map { $0.perEuro["USD"] }, [1.0, 1.1])
        let pair = try XCTUnwrap(OpenMarketClient.currencyPair("USDJPY=X"))
        XCTAssertEqual(try XCTUnwrap(OpenMarketClient.cross(days[1].perEuro, pair)), 150, accuracy: 0.001)
        let euro = try XCTUnwrap(OpenMarketClient.currencyPair("EURUSD=X"))
        XCTAssertEqual(OpenMarketClient.cross(days[1].perEuro, euro), 1.1)
        XCTAssertNil(OpenMarketClient.currencyPair("AAPL"))
        XCTAssertNil(OpenMarketClient.cross(days[1].perEuro, (base: "RUB", quote: "USD")))
    }

    func testYields() throws {
        let xml = """
        <?xml version="1.0"?><feed xmlns:d="x" xmlns:m="y"><entry><content><m:properties><d:NEW_DATE>2026-12-28T00:00:00</d:NEW_DATE>
        <d:BC_10YEAR>5.04</d:BC_10YEAR><d:BC_30YEAR>5.44</d:BC_30YEAR></m:properties></content></entry></feed>
        """
        let days = try OpenMarketClient.decodeYields(Data(xml.utf8))
        XCTAssertEqual(days.first?.values["BC_10YEAR"], 5.04)
        XCTAssertThrowsError(try OpenMarketClient.decodeYields(Data("<html></html>".utf8)))
    }

    func testRangesAndChange() throws {
        let days = (0..<60).map { (index: Int) -> PricePoint in PricePoint(date: Date(timeIntervalSince1970: Double(index) * 86_400), value: Double(index)) }
        let day = try OpenMarketClient.quote("EURUSD=X", days: days, range: .day)
        XCTAssertEqual(day.previousClose, 58)
        let week = try OpenMarketClient.quote("EURUSD=X", days: days, range: .week)
        XCTAssertEqual(week.points.count, 5)
        XCTAssertEqual(week.previousClose, 54)
        XCTAssertThrowsError(try OpenMarketClient.quote("EURUSD=X", days: days, range: .year))
    }

    func testStorySearchDecoding() throws {
        let json = """
        {"articles":[{"url":"https://www.example.com/a","title":"M3 . 0 earthquake strikes , officials say","seendate":"20261229T111500Z","domain":"example.com"},
        {"url":"https://www.example.com/b","title":"M3 . 0 earthquake strikes , officials say","seendate":"20261229T111500Z","domain":"example.com"},
        {"url":"ftp://x","title":"A title that is long enough","seendate":"20261229T111500Z","domain":"x.com"}]}
        """
        let items = try GDELTSearch.decode(Data(json.utf8))
        XCTAssertEqual(items.map(\.title), ["M3.0 earthquake strikes, officials say"])
        XCTAssertEqual(items.first?.sourceName, "example.com")
        XCTAssertEqual(try GDELTSearch.decode(Data("{}".utf8)).count, 0)
    }

    func testGateRetriesOnceThenHoldsOff() async throws {
        let gate = GDELTGate(spacing: .zero)
        let calls = Counter()
        let answer = try await gate.data { () async throws -> Data in
            if await calls.next() == 1 { throw ServiceError.badStatus(429) }
            return Data("{}".utf8)
        }
        XCTAssertEqual(answer.count, 2)
        for _ in 0..<2 {
            do {
                _ = try await gate.data { () async throws -> Data in
                    _ = await calls.next()
                    return Data("Please limit requests to one every 5 seconds".utf8)
                }
                XCTFail("Expected a refusal")
            } catch {
                XCTAssertEqual(error as? ServiceError, .badStatus(429))
            }
        }
        let total = await calls.count
        XCTAssertEqual(total, 4, "Two tries, then no more while it is blocked")
    }

    func testYieldChangeIsInBasisPoints() {
        let quote = Quote(symbol: "^TNX", name: "10-year", price: 5.04, previousClose: 4.14, asOf: .now)
        XCTAssertEqual(WorldMarkets.changeText(quote), "+90.0 bp")
        let stock = Quote(symbol: "AAPL", name: "Apple", price: 101, previousClose: 100, asOf: .now)
        XCTAssertEqual(WorldMarkets.changeText(stock), "+1.00%")
    }

    func testWidgetsReadWhatTheAppWrote() {
        let before = SharedBox.load()
        defer { if let before { SharedBox.save(before) } }
        XCTAssertTrue(SharedBox.save(.sample))
        XCTAssertTrue(SharedBox.save(.sample), "The second save replaces the first")
        XCTAssertEqual(SharedBox.load(), .sample)
    }

    func testWidgetBookRoundTrip() throws {
        let book = WidgetBook.sample
        let copy = try JSONDecoder().decode(WidgetBook.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(copy, book)
        XCTAssertEqual(book.board(UUID())?.code, "STR", "A deleted board falls back to the first")
        XCTAssertEqual(book.boards.first?.url?.host(), "board")
    }

    func testStockSearchDecoding() throws {
        let json = #"{"count":1,"result":[{"description":"APPLE INC","symbol":"AAPL","type":"Common Stock"}]}"#
        XCTAssertEqual(try FinnhubClient.decodeSearch(Data(json.utf8)), [SymbolMatch(symbol: "AAPL", name: "Apple Inc", exchange: "US", kind: "Equity")])
    }
}

private actor Counter {
    private(set) var count = 0
    func next() -> Int {
        count += 1
        return count
    }
}
