import Foundation

/// Daily US Treasury yields and European Central Bank reference rates, both free to reuse with credit.
/// Stocks come from Finnhub, with the user's own key.
struct OpenMarketClient: QuoteProviding {
    var http: HTTP = .shared
    private static let book = OpenRateBook()

    func quote(symbol: String, range: ChartRange) async throws -> Quote {
        if let field = Self.yieldFields[symbol] {
            return try Self.quote(symbol, days: try await Self.book.yields(http, field: field), range: range)
        }
        if let pair = Self.currencyPair(symbol) {
            return try Self.quote(symbol, days: try await Self.book.rates(http, pair: pair), range: range)
        }
        guard FinnhubClient.isPlainStock(symbol) else { throw ServiceError.noData }
        return try await FinnhubClient(http: http).quote(symbol: symbol)
    }

    static let yieldFields = ["^IRX": "BC_3MONTH", "UST2Y": "BC_2YEAR", "^FVX": "BC_5YEAR", "^TNX": "BC_10YEAR", "^TYX": "BC_30YEAR"]

    /// "GBPUSD=X" is how many dollars one pound buys.
    static func currencyPair(_ symbol: String) -> (base: String, quote: String)? {
        guard symbol.count == 8, symbol.hasSuffix("=X") else { return nil }
        return (String(symbol.prefix(3)), String(symbol.dropFirst(3).prefix(3)))
    }

    /// Days are oldest first. The change is against the day before for 1D, and against the day before the chart starts otherwise.
    static func quote(_ symbol: String, days: [PricePoint], range: ChartRange) throws -> Quote {
        guard let last = days.last else { throw ServiceError.noData }
        let count: Int
        switch range {
        case .day, .month: count = 22
        case .week: count = 5
        case .year: count = 250
        case .fiveYears: throw ServiceError.noData
        }
        // Currency rates go back 90 days, which is not a year.
        if range == .year, days.count < 200 { throw ServiceError.noData }
        let shown = Array(days.suffix(count))
        let before = days.count > shown.count ? days[days.count - shown.count - 1].value : (shown.first?.value ?? last.value)
        let dayBefore = days.count > 1 ? days[days.count - 2].value : last.value
        return Quote(symbol: symbol, name: WorldMarkets.name(symbol) ?? symbol, price: last.value,
                     previousClose: range == .day ? dayBefore : before, points: shown, asOf: .now)
    }

    /// One entry per day: currency code to units per euro.
    static func decodeRates(_ data: Data) throws -> [(date: Date, perEuro: [String: Double])] {
        let reader = RateReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse(), !reader.days.isEmpty else { throw ServiceError.decoding }
        return reader.days.sorted { $0.date < $1.date }
    }

    static func decodeYields(_ data: Data) throws -> [(date: Date, values: [String: Double])] {
        let reader = YieldReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse(), !reader.days.isEmpty else { throw ServiceError.decoding }
        return reader.days.sorted { $0.date < $1.date }
    }

    static func cross(_ day: [String: Double], _ pair: (base: String, quote: String)) -> Double? {
        let base = pair.base == "EUR" ? 1 : day[pair.base]
        let quote = pair.quote == "EUR" ? 1 : day[pair.quote]
        guard let base, let quote, base > 0 else { return nil }
        return quote / base
    }

    /// Noon UTC, so the day reads the same across the Americas and Europe.
    fileprivate static func day(_ text: String) -> Date? {
        try? Date(String(text.prefix(10)) + "T12:00:00Z", strategy: .iso8601)
    }

    private final class RateReader: NSObject, XMLParserDelegate {
        var days: [(date: Date, perEuro: [String: Double])] = []

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if let time = attributes["time"], let date = OpenMarketClient.day(time) {
                days.append((date, [:]))
            } else if let code = attributes["currency"], let rate = Double(attributes["rate"] ?? ""), !days.isEmpty {
                days[days.count - 1].perEuro[code] = rate
            }
        }
    }

    private final class YieldReader: NSObject, XMLParserDelegate {
        var days: [(date: Date, values: [String: Double])] = []
        private var text = ""
        private var date: Date?
        private var values: [String: Double] = [:]

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            text = ""
            if name == "entry" {
                date = nil
                values = [:]
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if name == "d:NEW_DATE" {
                date = OpenMarketClient.day(trimmed)
            } else if name.hasPrefix("d:BC_"), let value = Double(trimmed) {
                values[String(name.dropFirst(2))] = value
            } else if name == "entry", let date {
                days.append((date, values))
            }
        }
    }
}

/// Holds both files for an hour. They change once a day.
private actor OpenRateBook {
    private var rateTask: (date: Date, task: Task<[(date: Date, perEuro: [String: Double])], Error>)?
    private var yieldTask: (date: Date, task: Task<[(date: Date, values: [String: Double])], Error>)?

    func rates(_ http: HTTP, pair: (base: String, quote: String)) async throws -> [PricePoint] {
        let task: Task<[(date: Date, perEuro: [String: Double])], Error>
        if let held = rateTask, Date.now.timeIntervalSince(held.date) < 3600 {
            task = held.task
        } else {
            task = Task {
                guard let url = URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-hist-90d.xml") else { throw ServiceError.badURL }
                return try OpenMarketClient.decodeRates(try await http.data(url))
            }
            rateTask = (.now, task)
        }
        do {
            return try await task.value.compactMap { (day: (date: Date, perEuro: [String: Double])) -> PricePoint? in
                OpenMarketClient.cross(day.perEuro, pair).map { PricePoint(date: day.date, value: $0) }
            }
        } catch {
            rateTask = nil
            throw error
        }
    }

    func yields(_ http: HTTP, field: String) async throws -> [PricePoint] {
        let task: Task<[(date: Date, values: [String: Double])], Error>
        if let held = yieldTask, Date.now.timeIntervalSince(held.date) < 3600 {
            task = held.task
        } else {
            task = Task {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
                let year = calendar.component(.year, from: .now)
                async let before = Self.year(year - 1, http)
                // Empty for the first days of January.
                let current = (try? await Self.year(year, http)) ?? []
                let all = try await before + current
                return all
            }
            yieldTask = (.now, task)
        }
        do {
            return try await task.value.compactMap { (day: (date: Date, values: [String: Double])) -> PricePoint? in
                day.values[field].map { PricePoint(date: day.date, value: $0) }
            }
        } catch {
            yieldTask = nil
            throw error
        }
    }

    private static func year(_ year: Int, _ http: HTTP) async throws -> [(date: Date, values: [String: Double])] {
        let page = "https://home.treasury.gov/resource-center/data-chart-center/interest-rates/pages/xml"
        guard let url = URL(string: "\(page)?data=daily_treasury_yield_curve&field_tdr_date_value=\(year)") else { throw ServiceError.badURL }
        return try OpenMarketClient.decodeYields(try await http.data(url, timeout: 30))
    }
}
