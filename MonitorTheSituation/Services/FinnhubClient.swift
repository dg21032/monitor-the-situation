import Foundation

/// US stocks with the user's own free key.
struct FinnhubClient: SymbolSearching {
    var http: HTTP = .shared

    static func isPlainStock(_ symbol: String) -> Bool {
        !symbol.isEmpty && symbol.allSatisfy { ($0.isASCII && $0.isLetter) || $0 == "." }
    }

    /// Price and previous close. The free plan has no price history, so there is no line to draw.
    func quote(symbol: String) async throws -> Quote {
        let price = try Self.decode(try await get("quote", [URLQueryItem(name: "symbol", value: symbol.uppercased())]))
        return Quote(symbol: symbol, name: symbol, price: price.current, previousClose: price.previousClose, asOf: .now)
    }

    /// Rates and currencies are always found. Stocks need the key.
    func search(_ text: String) async throws -> [SymbolMatch] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let own = WorldMarkets.groups.flatMap { (group: WorldMarkets.Group) -> [SymbolMatch] in
            group.entries.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.symbol.localizedCaseInsensitiveContains(query) }
                .map { SymbolMatch(symbol: $0.symbol, name: $0.name, exchange: "", kind: group.name) }
        }
        do {
            return own + (try Self.decodeSearch(try await get("search", [URLQueryItem(name: "q", value: query), URLQueryItem(name: "exchange", value: "US")])))
        } catch {
            if own.isEmpty { throw error }
            return own
        }
    }

    private func get(_ path: String, _ items: [URLQueryItem]) async throws -> Data {
        guard let token = KeychainStore.read(KeychainStore.finnhub), !token.isEmpty else { throw ServiceError.missingKey }
        var components = URLComponents(string: "https://finnhub.io/api/v1/" + path)
        components?.queryItems = items
        guard let url = components?.url else { throw ServiceError.badURL }
        return try await http.data(url, headers: ["X-Finnhub-Token": token])
    }

    static func decode(_ data: Data) throws -> FinnhubPrice {
        guard let response = try? JSONDecoder().decode(PriceResponse.self, from: data) else { throw ServiceError.decoding }
        // Unknown symbols come back as zeros.
        guard let current = response.c, current > 0, let previous = response.pc, previous > 0 else { throw ServiceError.noData }
        return FinnhubPrice(current: current, previousClose: previous)
    }

    static func decodeSearch(_ data: Data) throws -> [SymbolMatch] {
        guard let response = try? JSONDecoder().decode(SearchResponse.self, from: data) else { throw ServiceError.decoding }
        return (response.result ?? []).prefix(12).map { (row: SearchResponse.Row) -> SymbolMatch in
            SymbolMatch(symbol: row.symbol, name: (row.description ?? row.symbol).capitalized, exchange: "US",
                        kind: row.type == "Common Stock" ? "Equity" : (row.type ?? ""))
        }
    }

    private struct PriceResponse: Decodable {
        var c: Double?
        var pc: Double?
    }

    private struct SearchResponse: Decodable {
        struct Row: Decodable {
            var symbol: String
            var description: String?
            var type: String?
        }
        var result: [Row]?
    }
}

struct FinnhubPrice: Equatable, Sendable {
    var current: Double
    var previousClose: Double
}
