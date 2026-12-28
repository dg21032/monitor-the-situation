import Foundation

/// Arithmetic behind the charts. Every series is oldest first.
enum ChartMath {
    static let day: TimeInterval = 86_400

    /// Averages of `period` closes. The first one falls on the `period`th point.
    static func movingAverage(_ points: [PricePoint], period: Int) -> [PricePoint] {
        guard period > 0, points.count >= period else { return [] }
        var result: [PricePoint] = []
        var sum = 0.0
        for (index, point) in points.enumerated() {
            sum += point.value
            if index >= period { sum -= points[index - period].value }
            if index >= period - 1 { result.append(PricePoint(date: point.date, value: sum / Double(period))) }
        }
        return result
    }

    /// True when the usual gap between points is about one trading day, not minutes or a week.
    static func isDaily(_ points: [PricePoint]) -> Bool {
        guard points.count > 2 else { return false }
        let gaps = zip(points.dropFirst(), points).map { pair -> TimeInterval in
            pair.0.date.timeIntervalSince(pair.1.date)
        }.sorted()
        let median = gaps[gaps.count / 2]
        return median >= day / 2 && median <= day * 4
    }

    /// Enough daily points to draw a line of at least two averages.
    static func canAverage(_ points: [PricePoint], period: Int) -> Bool {
        points.count > period && isDaily(points)
    }

    /// The last value at or before `date`. Nil before the series starts.
    static func value(at date: Date, in points: [PricePoint]) -> Double? {
        var low = 0
        var high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].date <= date { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? nil : points[low - 1].value
    }

    /// Puts every series on the same dates, from the first date they all have.
    /// A series with no point on a date carries its last value forward. Empty if any series is empty.
    static func align(_ series: [[PricePoint]]) -> [[PricePoint]] {
        let firsts = series.compactMap { $0.first?.date }
        guard firsts.count == series.count, let start = firsts.max() else { return [] }
        let all = Set(series.flatMap { $0.map(\.date) })
        let dates = all.filter { $0 >= start }.sorted()
        return series.map { points -> [PricePoint] in
            dates.compactMap { date -> PricePoint? in
                value(at: date, in: points).map { PricePoint(date: date, value: $0) }
            }
        }
    }

    /// Aligned series as percent change from the common start: 5 means +5%.
    /// A series that starts at zero or below has no percent change and comes back empty.
    static func rebased(_ series: [[PricePoint]]) -> [[PricePoint]] {
        align(series).map { points -> [PricePoint] in
            guard let base = points.first?.value, base > 0 else { return [] }
            return points.map { PricePoint(date: $0.date, value: ($0.value / base - 1) * 100) }
        }
    }

    static func highLow(points: [PricePoint], bars: [PriceBar]?) -> (high: Double, low: Double)? {
        if let bars, !bars.isEmpty, let high = bars.map(\.high).max(), let low = bars.map(\.low).min() {
            return (high, low)
        }
        let values = points.map(\.value)
        guard let high = values.max(), let low = values.min() else { return nil }
        return (high, low)
    }

    /// How many bars each candle must hold so that each gets `slot` points of width.
    static func groupSize(count: Int, width: Double, slot: Double) -> Int {
        let fits = max(1, Int(width / slot))
        return max(1, (count + fits - 1) / fits)
    }

    /// Merges runs of `size` bars, counted back from the newest so the latest candle is a full one.
    static func aggregate(_ bars: [PriceBar], size: Int) -> [ChartSlot] {
        let step = max(1, size)
        var result: [ChartSlot] = []
        var end = bars.count
        while end > 0 {
            let group = bars[max(0, end - step)..<end]
            if let first = group.first, let last = group.last {
                let merged = PriceBar(date: first.date, open: first.open,
                                      high: group.map(\.high).max() ?? first.high,
                                      low: group.map(\.low).min() ?? first.low,
                                      close: last.close,
                                      volume: group.reduce(0) { $0 + $1.volume })
                result.append(ChartSlot(bar: merged, end: last.date))
            }
            end -= step
        }
        return result.reversed()
    }

    /// Moves label positions apart by at least `gap`, keeping their order and staying inside `lower...upper`
    /// when there is room for all of them. Results are in the order given.
    static func spread(_ positions: [Double], gap: Double, lower: Double, upper: Double) -> [Double] {
        let order = positions.indices.sorted { positions[$0] < positions[$1] }
        var result = positions
        var floor = lower
        for index in order {
            result[index] = max(positions[index], floor)
            floor = result[index] + gap
        }
        var ceiling = upper
        for index in order.reversed() {
            result[index] = min(result[index], ceiling)
            ceiling = result[index] - gap
        }
        return result
    }
}

/// One candle: a bar, or several merged. `bar.date` is where it starts and `end` is its last bar's date.
struct ChartSlot: Equatable, Sendable {
    var bar: PriceBar
    var end: Date
}
