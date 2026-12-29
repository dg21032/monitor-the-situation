#if !STORE_EDITION
import Foundation

/// Yahoo's search endpoint. No key needed.
struct SymbolSearchClient: SymbolSearching {
    var http: HTTP = .shared

    func search(_ text: String) async throws -> [SymbolMatch] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        guard let url = Self.url(query) else { throw ServiceError.badURL }
        return try Self.decode(try await http.data(url))
    }

    static func url(_ query: String) -> URL? {
        var components = URLComponents(string: "https://query1.finance.yahoo.com/v1/finance/search")
        components?.queryItems = [URLQueryItem(name: "q", value: query),
                                  URLQueryItem(name: "quotesCount", value: "12"),
                                  URLQueryItem(name: "newsCount", value: "0")]
        let encoded = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = encoded
        return components?.url
    }

    static func decode(_ data: Data) throws -> [SymbolMatch] {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw ServiceError.decoding
        }
        var seen = Set<String>()
        return (response.quotes ?? []).compactMap { (quote: Entry) -> SymbolMatch? in
            guard let symbol = quote.symbol, !symbol.isEmpty, seen.insert(symbol).inserted else { return nil }
            return SymbolMatch(symbol: symbol, name: quote.longname ?? quote.shortname ?? symbol,
                               exchange: quote.exchDisp ?? "", kind: kind(quote.quoteType ?? ""))
        }
    }

    private static func kind(_ type: String) -> String {
        switch type {
        case "EQUITY": "Equity"
        case "ETF": "ETF"
        case "INDEX": "Index"
        case "CURRENCY": "Currency"
        case "CRYPTOCURRENCY": "Crypto"
        case "FUTURE": "Future"
        case "MUTUALFUND": "Fund"
        default: type.capitalized
        }
    }

    private struct Response: Decodable { var quotes: [Entry]? }
    private struct Entry: Decodable {
        var symbol: String?
        var shortname: String?
        var longname: String?
        var exchDisp: String?
        var quoteType: String?
    }
}
#endif
