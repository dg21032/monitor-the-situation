import Foundation

/// Breakdowns of the holdings priced in one currency. Currencies are never mixed.
enum PortfolioMath {
    static let otherIndustry = "Other"

    /// All lots of one symbol together.
    struct Holding: Identifiable, Equatable, Sendable {
        var symbol: String
        var quantity: Double
        /// Per share price multiplier: 0.01 for prices in pence.
        var scale: Double
        var value: Double
        var dayChange: Double
        var id: String { symbol }
    }

    struct Share: Identifiable, Equatable, Sendable {
        var name: String
        var value: Double
        /// 0...1
        var weight: Double
        var id: String { name }
    }

    struct Comparison: Equatable, Sendable {
        /// Percent units.
        var portfolio: Double
        var benchmark: Double
        /// The first date every series has.
        var start: Date
        var included: [String]
    }

    /// Largest value first.
    static func holdings(positions: [Position], quotes: [String: Quote], currency: String) -> [Holding] {
        var bySymbol: [String: Holding] = [:]
        for position in positions {
            guard let quote = quotes[position.symbol] else { continue }
            let unit = TilePortfolioSummary.normalized(quote)
            guard unit.currency == currency else { continue }
            var held = bySymbol[position.symbol]
                ?? Holding(symbol: position.symbol, quantity: 0, scale: unit.scale, value: 0, dayChange: 0)
            held.quantity += position.quantity
            held.value += position.quantity * quote.price * unit.scale
            held.dayChange += position.quantity * quote.change * unit.scale
            bySymbol[position.symbol] = held
        }
        return bySymbol.values.sorted { $0.value != $1.value ? $0.value > $1.value : $0.symbol < $1.symbol }
    }

    /// What moved the total today, largest amount first in either direction.
    static func drivers(_ holdings: [Holding]) -> [Holding] {
        holdings.sorted {
            abs($0.dayChange) != abs($1.dayChange) ? abs($0.dayChange) > abs($1.dayChange) : $0.symbol < $1.symbol
        }
    }

    static func weights(_ holdings: [Holding]) -> [Share] {
        let total = holdings.reduce(0) { $0 + $1.value }
        guard total > 0 else { return [] }
        return holdings.map { Share(name: $0.symbol, value: $0.value, weight: $0.value / total) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.name < $1.name }
    }

    /// `industries` is keyed by symbol. Largest first, with "Other" last.
    static func industryMix(_ holdings: [Holding], industries: [String: String]) -> [Share] {
        let total = holdings.reduce(0) { $0 + $1.value }
        guard total > 0 else { return [] }
        var sums: [String: Double] = [:]
        for holding in holdings {
            let name = industries[holding.symbol] ?? ""
            sums[name.isEmpty ? otherIndustry : name, default: 0] += holding.value
        }
        return sums.map { Share(name: $0.key, value: $0.value, weight: $0.value / total) }
            .sorted { (a: Share, b: Share) -> Bool in
                if (a.name == otherIndustry) != (b.name == otherIndustry) { return b.name == otherIndustry }
                return a.value != b.value ? a.value > b.value : a.name < b.name
            }
    }

    /// Price return of today's quantities over the history, against the benchmark over the same dates.
    /// Holdings without history are left out and not listed in `included`.
    static func comparison(_ holdings: [Holding], history: [String: [PricePoint]], benchmark: [PricePoint]) -> Comparison? {
        let usable = holdings.filter { (history[$0.symbol]?.count ?? 0) > 1 }
        guard !usable.isEmpty, benchmark.count > 1 else { return nil }
        let aligned = ChartMath.align(usable.map { history[$0.symbol] ?? [] } + [benchmark])
        guard let index = aligned.last, index.count > 1,
              let start = index.first, let end = index.last, start.value > 0 else { return nil }
        var before = 0.0
        var after = 0.0
        for (holding, points) in zip(usable, aligned) {
            before += holding.quantity * holding.scale * (points.first?.value ?? 0)
            after += holding.quantity * holding.scale * (points.last?.value ?? 0)
        }
        guard before > 0 else { return nil }
        return Comparison(portfolio: (after / before - 1) * 100,
                          benchmark: (end.value / start.value - 1) * 100,
                          start: start.date,
                          included: usable.map(\.symbol))
    }
}
