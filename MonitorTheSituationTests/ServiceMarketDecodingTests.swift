import XCTest
@testable import MonitorTheSituation

final class ServiceMarketDecodingTests: XCTestCase {
    private let fixture = """
    {"chart":{"result":[{"meta":{"currency":"USD","regularMarketPrice":105.5,"chartPreviousClose":90,
    "previousClose":100,"shortName":"Example Inc","regularMarketTime":1790000000},
    "timestamp":[1790000000,1790000300,1790000600],
    "indicators":{"quote":[{"close":[101.0,null,105.5]}]}}],"error":null}}
    """

    func testDayUsesPreviousClose() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let quote = try MarketClient.decodeYahoo(Data(fixture.utf8), symbol: "EX", range: .day, now: now)
        XCTAssertEqual(quote.price, 105.5)
        XCTAssertEqual(quote.previousClose, 100)
        XCTAssertEqual(quote.name, "Example Inc")
        XCTAssertEqual(quote.points.count, 2)
        XCTAssertEqual(quote.asOf, now)
    }

    func testLongerRangeUsesChartPreviousClose() throws {
        let quote = try MarketClient.decodeYahoo(Data(fixture.utf8), symbol: "EX", range: .month)
        XCTAssertEqual(quote.previousClose, 90)
    }

    func testEmptyResultIsNoData() {
        let data = Data(#"{"chart":{"result":null,"error":{"code":"Not Found"}}}"#.utf8)
        XCTAssertThrowsError(try MarketClient.decodeYahoo(data, symbol: "EX", range: .day)) { error in
            XCTAssertEqual(error as? ServiceError, .noData)
        }
    }

    func testFinnhub() throws {
        let price = try MarketClient.decodeFinnhub(Data(#"{"c":12.5,"pc":12,"t":1790000000}"#.utf8))
        XCTAssertEqual(price, FinnhubPrice(current: 12.5, previousClose: 12))
        XCTAssertThrowsError(try MarketClient.decodeFinnhub(Data(#"{"c":0,"pc":0,"t":0}"#.utf8)))
    }

    func testSymbols() throws {
        XCTAssertTrue(MarketClient.isPlainStock("BRK.B"))
        XCTAssertFalse(MarketClient.isPlainStock("^GSPC"))
        XCTAssertFalse(MarketClient.isPlainStock("BTC-USD"))
        let index = try XCTUnwrap(MarketClient.yahooURL(symbol: "^GSPC", range: .day))
        XCTAssertTrue(index.absoluteString.contains("/chart/%5EGSPC?range=1d&interval=5m"))
        let future = try XCTUnwrap(MarketClient.yahooURL(symbol: "CL=F", range: .year))
        XCTAssertTrue(future.absoluteString.contains("/chart/CL%3DF?range=1y&interval=1wk"))
    }
}
