import XCTest
@testable import MonitorTheSituation

final class ChartMathTests: XCTestCase {
    private func point(_ day: Double, _ value: Double) -> PricePoint {
        PricePoint(date: Date(timeIntervalSince1970: day * 86_400), value: value)
    }

    private func bar(_ day: Double, _ open: Double, _ high: Double, _ low: Double, _ close: Double) -> PriceBar {
        PriceBar(date: Date(timeIntervalSince1970: day * 86_400), open: open, high: high, low: low, close: close, volume: 10)
    }

    func testMovingAverage() {
        let points = [point(1, 2), point(2, 4), point(3, 6), point(4, 10)]
        XCTAssertEqual(ChartMath.movingAverage(points, period: 3), [point(3, 4), point(4, 20.0 / 3)])
        XCTAssertTrue(ChartMath.movingAverage(points, period: 5).isEmpty)
    }

    func testAveragesNeedDailyPoints() {
        let daily = (0..<60).map { point(Double($0), 1) }
        let weekly = (0..<60).map { point(Double($0) * 7, 1) }
        XCTAssertTrue(ChartMath.canAverage(daily, period: 50))
        XCTAssertFalse(ChartMath.canAverage(daily, period: 200))
        XCTAssertFalse(ChartMath.canAverage(weekly, period: 50))
    }

    func testValueAtDate() {
        let points = [point(2, 5), point(4, 7)]
        XCTAssertNil(ChartMath.value(at: point(1, 0).date, in: points))
        XCTAssertEqual(ChartMath.value(at: point(3, 0).date, in: points), 5)
        XCTAssertEqual(ChartMath.value(at: point(4, 0).date, in: points), 7)
    }

    func testRebaseAlignsAndCarriesForward() {
        let a = [point(1, 100), point(2, 110), point(3, 120), point(4, 99)]
        let b = [point(2, 50), point(4, 60)]
        let result = ChartMath.rebased([a, b])
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0].map(\.date), [point(2, 0).date, point(3, 0).date, point(4, 0).date])
        XCTAssertEqual(result[0][0].value, 0, accuracy: 0.0001)
        XCTAssertEqual(result[0][2].value, -10, accuracy: 0.0001)
        XCTAssertEqual(result[1][1].value, 0, accuracy: 0.0001)
        XCTAssertEqual(result[1][2].value, 20, accuracy: 0.0001)
        XCTAssertTrue(ChartMath.align([a, []]).isEmpty)
    }

    func testHighLow() {
        let fromBars = ChartMath.highLow(points: [point(1, 5)], bars: [bar(1, 5, 9, 2, 5)])
        XCTAssertEqual(fromBars?.high, 9)
        XCTAssertEqual(fromBars?.low, 2)
        let fromPoints = ChartMath.highLow(points: [point(1, 5), point(2, 3)], bars: nil)
        XCTAssertEqual(fromPoints?.high, 5)
        XCTAssertEqual(fromPoints?.low, 3)
    }

    func testCandleGroups() {
        XCTAssertEqual(ChartMath.groupSize(count: 252, width: 300, slot: 6), 6)
        XCTAssertEqual(ChartMath.groupSize(count: 22, width: 300, slot: 6), 1)
        let bars = [bar(1, 1, 3, 1, 2), bar(2, 2, 5, 2, 4), bar(3, 4, 6, 3, 5)]
        let merged = ChartMath.aggregate(bars, size: 2)
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].bar, bars[0])
        XCTAssertEqual(merged[1].bar.open, 2)
        XCTAssertEqual(merged[1].bar.high, 6)
        XCTAssertEqual(merged[1].bar.low, 2)
        XCTAssertEqual(merged[1].bar.close, 5)
        XCTAssertEqual(merged[1].bar.volume, 20)
        XCTAssertEqual(merged[1].end, bars[2].date)
    }

    func testSpread() {
        XCTAssertEqual(ChartMath.spread([50, 52, 10], gap: 10, lower: 0, upper: 100), [50, 60, 10])
        XCTAssertEqual(ChartMath.spread([98, 99], gap: 10, lower: 0, upper: 100), [90, 100])
    }
}
