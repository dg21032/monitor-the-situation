import XCTest
@testable import MonitorTheSituation

final class PortfolioMathTests: XCTestCase {
    private func quote(_ symbol: String, _ price: Double, _ previous: Double, _ currency: String = "USD") -> Quote {
        Quote(symbol: symbol, name: symbol, price: price, previousClose: previous, currency: currency, asOf: .now)
    }

    private func point(_ day: Double, _ value: Double) -> PricePoint {
        PricePoint(date: Date(timeIntervalSince1970: day * 86_400), value: value)
    }

    private var holdings: [PortfolioMath.Holding] {
        let positions = [Position(symbol: "AAA", quantity: 1, costBasis: 1),
                         Position(symbol: "BBB", quantity: 10, costBasis: 1),
                         Position(symbol: "AAA", quantity: 1, costBasis: 1),
                         Position(symbol: "EUR", quantity: 5, costBasis: 1)]
        let quotes = ["AAA": quote("AAA", 100, 90), "BBB": quote("BBB", 60, 63), "EUR": quote("EUR", 10, 9, "EUR")]
        return PortfolioMath.holdings(positions: positions, quotes: quotes, currency: "USD")
    }

    func testHoldingsMergeLotsAndKeepOneCurrency() {
        XCTAssertEqual(holdings.map(\.symbol), ["BBB", "AAA"])
        XCTAssertEqual(holdings.map(\.value), [600, 200])
        XCTAssertEqual(holdings.map(\.dayChange), [-30, 20])
    }

    func testDriversAndWeights() {
        XCTAssertEqual(PortfolioMath.drivers(holdings).map(\.symbol), ["BBB", "AAA"])
        XCTAssertEqual(PortfolioMath.weights(holdings).map(\.weight), [0.75, 0.25])
    }

    func testIndustryMixPutsOtherLast() {
        let mix = PortfolioMath.industryMix(holdings, industries: ["AAA": "Software"])
        XCTAssertEqual(mix.map(\.name), ["Software", "Other"])
        XCTAssertEqual(mix.map(\.weight), [0.25, 0.75])
    }

    func testComparisonUsesTodaysQuantities() throws {
        // Start: 10 x 50 + 2 x 100 = 700. End: 10 x 60 + 2 x 150 = 900.
        let history = ["AAA": [point(1, 100), point(2, 150)], "BBB": [point(1, 50), point(2, 60)]]
        let result = try XCTUnwrap(PortfolioMath.comparison(holdings, history: history,
                                                            benchmark: [point(1, 1000), point(2, 1100)]))
        XCTAssertEqual(result.portfolio, 200.0 / 7, accuracy: 0.0001)
        XCTAssertEqual(result.benchmark, 10, accuracy: 0.0001)
        XCTAssertEqual(result.included, ["BBB", "AAA"])
        XCTAssertNil(PortfolioMath.comparison(holdings, history: [:], benchmark: [point(1, 1), point(2, 2)]))
    }
}
