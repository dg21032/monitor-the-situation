import Foundation

/// GDELT's coverage timeline.
struct VolumeClient: VolumeProviding {
    var http: HTTP = .shared

    func volume(for query: String) async throws -> [VolumePoint] {
        let converted = Self.gdeltQuery(query)
        guard !converted.isEmpty else { throw ServiceError.noData }
        guard let url = Self.url(for: converted) else { throw ServiceError.badURL }
        let http = self.http
        let data = try await GDELTGate.shared.data { try await http.data(url, timeout: 40) }
        return try Self.decode(data)
    }

    /// "a b OR c" becomes ("a b" OR c), and a lone "a b" becomes "a b" in quotes.
    static func gdeltQuery(_ query: String) -> String {
        let terms: [String] = query.components(separatedBy: " OR ").compactMap { (part: String) -> String? in
            let words = part.replacingOccurrences(of: "\"", with: " ")
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
            let term = words.joined(separator: " ")
            if term.isEmpty { return nil }
            // GDELT also rejects bare hyphenated words.
            return words.count > 1 || term.contains("-") ? "\"\(term)\"" : term
        }
        if terms.count > 1 { return "(" + terms.joined(separator: " OR ") + ")" }
        return terms.first ?? ""
    }

    static func url(for gdeltQuery: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.gdeltproject.org"
        components.path = "/api/v2/doc/doc"
        components.queryItems = [
            URLQueryItem(name: "query", value: gdeltQuery),
            URLQueryItem(name: "mode", value: "timelinevol"),
            URLQueryItem(name: "timespan", value: "7d"),
            URLQueryItem(name: "format", value: "json"),
        ]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    static func decode(_ data: Data) throws -> [VolumePoint] {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        // Errors arrive as plain text with status 200.
        if !text.hasPrefix("{") {
            if text.lowercased().contains("limit") { throw ServiceError.badStatus(429) }
            throw ServiceError.decoding
        }
        guard let response = try? JSONDecoder().decode(GDELTResponse.self, from: data) else {
            throw ServiceError.decoding
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"

        let entries = response.timeline?.first?.data ?? []
        let points: [VolumePoint] = entries.compactMap { (entry: GDELTResponse.Entry) -> VolumePoint? in
            guard let date = formatter.date(from: entry.date) else { return nil }
            return VolumePoint(date: date, value: entry.value)
        }
        if points.isEmpty { throw ServiceError.noData }
        return points
    }
}

private struct GDELTResponse: Decodable {
    struct Entry: Decodable {
        var date: String
        var value: Double
    }
    struct Series: Decodable { var data: [Entry] }
    var timeline: [Series]?
}
