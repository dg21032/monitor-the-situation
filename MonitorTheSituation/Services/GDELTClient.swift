import Foundation

/// Every GDELT request goes through here, one at a time. It refuses callers who ask more than once every 5 seconds.
actor GDELTGate {
    static let shared = GDELTGate()

    private let spacing: Duration
    private var tail: Task<Data, Error>?
    private var hasAsked = false
    private var blockedUntil: Date?
    private var refusals = 0

    init(spacing: Duration = .seconds(6)) { self.spacing = spacing }

    func data(_ load: @escaping @Sendable () async throws -> Data) async throws -> Data {
        let previous = tail
        let task = Task { () throws -> Data in
            _ = await previous?.result
            return try await self.ask(load)
        }
        tail = task
        return try await task.value
    }

    /// Tries twice, because a refusal is often cleared by the next request. Then nobody asks for 80 seconds,
    /// and twice as long after every further refusal, up to 15 minutes.
    private func ask(_ load: @Sendable () async throws -> Data) async throws -> Data {
        if let blockedUntil, blockedUntil > .now { throw ServiceError.badStatus(429) }
        for attempt in 0..<2 {
            if hasAsked { try await Task.sleep(for: spacing) }
            hasAsked = true
            do {
                let data = try await load()
                if Self.isRefusal(data) { throw ServiceError.badStatus(429) }
                refusals = 0
                return data
            } catch ServiceError.badStatus(429) where attempt == 0 {
                continue
            } catch ServiceError.badStatus(429) {
                blockedUntil = Date.now.addingTimeInterval(min(80 * pow(2, Double(refusals)), 900))
                refusals += 1
                throw ServiceError.badStatus(429)
            }
        }
        throw ServiceError.badStatus(429)
    }

    /// Some refusals arrive as plain text with status 200.
    static func isRefusal(_ data: Data) -> Bool {
        data.count < 2000 && String(decoding: data, as: UTF8.self).lowercased().contains("limit requests")
    }
}

/// Finds recent articles in GDELT's open index of world news. Headlines, outlets and links only.
actor GDELTSearch {
    static let shared = GDELTSearch()

    private let http: HTTP
    private let gate: GDELTGate
    private var held: [String: (date: Date, items: [SignalItem])] = [:]

    init(http: HTTP = .shared, gate: GDELTGate = .shared) {
        self.http = http
        self.gate = gate
    }

    func search(_ query: String) async throws -> [SignalItem] {
        let converted = VolumeClient.gdeltQuery(query)
        guard !converted.isEmpty else { return [] }
        if let known = held[converted], Date.now.timeIntervalSince(known.date) < 20 * 60 { return known.items }
        guard let url = Self.url(for: converted) else { throw ServiceError.badURL }
        let http = self.http
        do {
            let items = try Self.decode(try await gate.data { try await http.data(url, timeout: 40) })
            held[converted] = (.now, items)
            return items
        } catch {
            // What was found earlier still stands.
            if let known = held[converted] { return known.items }
            throw error
        }
    }

    static func url(for gdeltQuery: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.gdeltproject.org"
        components.path = "/api/v2/doc/doc"
        components.queryItems = [
            URLQueryItem(name: "query", value: gdeltQuery + " sourcelang:english"),
            URLQueryItem(name: "mode", value: "artlist"),
            URLQueryItem(name: "timespan", value: "2d"),
            URLQueryItem(name: "maxrecords", value: "75"),
            URLQueryItem(name: "sort", value: "hybridrel"),
            URLQueryItem(name: "format", value: "json"),
        ]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    static func decode(_ data: Data) throws -> [SignalItem] {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { throw ServiceError.decoding }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        var seen = Set<String>()
        return (response.articles ?? []).compactMap { (row: Response.Article) -> SignalItem? in
            let title = tidy(row.title ?? "")
            guard let url = URL(string: row.url), let scheme = url.scheme, scheme.hasPrefix("http"),
                  title.count >= 12, let date = formatter.date(from: row.seendate ?? "") else { return nil }
            let outlet = (row.domain ?? url.host() ?? "").replacingOccurrences(of: "www.", with: "")
            // Sites repost the same headline under several addresses.
            guard !outlet.isEmpty, seen.insert(outlet + "|" + title.lowercased()).inserted else { return nil }
            return SignalItem(id: "gdelt-" + row.url, kind: .article, title: title, url: url, sourceID: "gdelt", sourceName: outlet, publishedAt: date)
        }
    }

    /// GDELT writes "M3 . 0 quake , experts say". Closes those gaps.
    static func tidy(_ title: String) -> String {
        title.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(\\d) ([.,:]) (\\d)", with: "$1$2$3", options: .regularExpression)
            .replacingOccurrences(of: " ([.,:;!?%)])", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "([($]) ", with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private struct Response: Decodable {
        struct Article: Decodable {
            var url: String
            var title: String?
            var seendate: String?
            var domain: String?
        }
        var articles: [Article]?
    }
}
