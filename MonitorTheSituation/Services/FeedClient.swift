import Foundation

struct FeedClient: FeedProviding {
    var http: HTTP = .shared

    func items(from source: FeedSource) async throws -> [SignalItem] {
        let data = try await http.data(source.url)
        return try RSSParser.parse(data, source: source)
    }

    #if STORE_EDITION
    func search(_ query: String) async throws -> [SignalItem] { try await GDELTSearch.shared.search(query) }
    #else
    func search(_ query: String) async throws -> [SignalItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard let url = Self.searchURL(trimmed) else { throw ServiceError.badURL }
        let source = FeedSource(id: "news-search", name: "Google News", url: url, category: .custom)
        return try await items(from: source)
    }

    static func searchURL(_ query: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "news.google.com"
        components.path = "/rss/search"
        components.queryItems = [
            URLQueryItem(name: "q", value: query + " when:2d"),
            URLQueryItem(name: "hl", value: "en-US"),
            URLQueryItem(name: "gl", value: "US"),
            URLQueryItem(name: "ceid", value: "US:en"),
        ]
        // URLComponents leaves "+" alone, and servers read it as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
    #endif
}
