#if !STORE_EDITION
import Foundation

/// Yahoo's chart endpoint by default. With a saved Finnhub key, US stock prices for 1D come from Finnhub.
struct MarketClient: QuoteProviding {
    var http: HTTP = .shared

    func quote(symbol: String, range: ChartRange) async throws -> Quote {
        guard range == .day, FinnhubClient.isPlainStock(symbol),
              let token = KeychainStore.read(KeychainStore.finnhub), !token.isEmpty else {
            return try await yahooQuote(symbol: symbol, range: range)
        }

        async let live = finnhubPrice(symbol: symbol)
        do {
            var quote = try await yahooQuote(symbol: symbol, range: range)
            if let price = await live {
                quote.price = price.price
                quote.previousClose = price.previousClose
            }
            return quote
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            guard let price = await live else { throw error }
            return price
        }
    }

    private func yahooQuote(symbol: String, range: ChartRange) async throws -> Quote {
        guard let url = Self.yahooURL(symbol: symbol, range: range) else { throw ServiceError.badURL }
        let data = try await http.data(url)
        return try Self.decodeYahoo(data, symbol: symbol, range: range)
    }

    private func finnhubPrice(symbol: String) async -> Quote? {
        try? await FinnhubClient(http: http).quote(symbol: symbol)
    }

    static func yahooURL(symbol: String, range: ChartRange) -> URL? {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._")
        guard let encoded = symbol.addingPercentEncoding(withAllowedCharacters: allowed), !encoded.isEmpty else { return nil }
        let window: (range: String, interval: String)
        switch range {
        case .day: window = ("1d", "5m")
        case .week: window = ("5d", "30m")
        case .month: window = ("1mo", "1d")
        case .year: window = ("1y", "1d")
        case .fiveYears: window = ("5y", "1wk")
        }
        return URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?range=\(window.range)&interval=\(window.interval)")
    }

    static func decodeYahoo(_ data: Data, symbol: String, range: ChartRange, now: Date = .now) throws -> Quote {
        guard let response = try? JSONDecoder().decode(YahooResponse.self, from: data) else {
            throw ServiceError.decoding
        }
        guard let result = response.chart.result?.first else { throw ServiceError.noData }

        let times = result.timestamp ?? []
        let closes = result.indicators?.quote?.first?.close ?? []
        let points: [PricePoint] = zip(times, closes).compactMap { pair -> PricePoint? in
            guard let close = pair.1 else { return nil }
            return PricePoint(date: Date(timeIntervalSince1970: pair.0), value: close)
        }

        let bars = Self.bars(times: times, series: result.indicators?.quote?.first)

        let meta = result.meta
        guard let price = meta.regularMarketPrice ?? points.last?.value else { throw ServiceError.noData }
        // Over longer ranges the change is measured from the close before the chart starts.
        let baseline = range == .day
            ? (meta.previousClose ?? meta.chartPreviousClose)
            : (meta.chartPreviousClose ?? meta.previousClose)

        return Quote(symbol: symbol, name: meta.shortName ?? meta.longName ?? symbol, price: price,
                     previousClose: baseline ?? points.first?.value ?? price,
                     currency: meta.currency ?? "USD", points: points, bars: bars.isEmpty ? nil : bars, asOf: now)
    }

    /// A row with any value missing is left out.
    private static func bars(times: [Double], series: YahooResponse.Series?) -> [PriceBar] {
        guard let series, let opens = series.open, let highs = series.high, let lows = series.low,
              let closes = series.close, let volumes = series.volume else { return [] }
        let count = min(times.count, opens.count, highs.count, lows.count, closes.count, volumes.count)
        return (0..<count).compactMap { (index: Int) -> PriceBar? in
            guard let open = opens[index], let high = highs[index], let low = lows[index],
                  let close = closes[index], let volume = volumes[index] else { return nil }
            return PriceBar(date: Date(timeIntervalSince1970: times[index]), open: open, high: high,
                            low: low, close: close, volume: volume)
        }
    }
}

private struct YahooResponse: Decodable {
    struct Chart: Decodable { var result: [Entry]? }
    struct Entry: Decodable {
        var meta: Meta
        var timestamp: [Double]?
        var indicators: Indicators?
    }
    struct Meta: Decodable {
        var regularMarketPrice: Double?
        var chartPreviousClose: Double?
        var previousClose: Double?
        var currency: String?
        var shortName: String?
        var longName: String?
    }
    struct Indicators: Decodable { var quote: [Series]? }
    struct Series: Decodable {
        var open: [Double?]?
        var high: [Double?]?
        var low: [Double?]?
        var close: [Double?]?
        var volume: [Double?]?
    }
    var chart: Chart
}
#endif
