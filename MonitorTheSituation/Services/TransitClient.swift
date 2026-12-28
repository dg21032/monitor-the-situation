import Foundation

/// Daily ships through the Strait of Hormuz: IMF PortWatch counts, republished by Straits.
/// PortWatch's own service is usually over its request limit.
struct TransitClient: TransitProviding {
    var http: HTTP = .shared

    func transits(passage: String) async throws -> [DailyTransits] {
        guard passage == "hormuz", let url = URL(string: "https://straits.live/data/transits.csv") else { throw ServiceError.noData }
        return try TransitClient.decode(try await http.data(url, headers: ["User-Agent": VesselClient.userAgent]))
    }

    /// Columns: date, n_total, n_tanker, n_cargo.
    static func decode(_ data: Data) throws -> [DailyTransits] {
        guard let text = String(data: data, encoding: .utf8), text.hasPrefix("date,n_total,n_tanker") else { throw ServiceError.decoding }
        let days = text.split(whereSeparator: \.isNewline).dropFirst().compactMap { (line: Substring) -> DailyTransits? in
            let cells = line.split(separator: ",", omittingEmptySubsequences: false)
            guard cells.count >= 3, let date = try? Date(String(cells[0]), strategy: .iso8601.year().month().day()),
                  let total = Int(cells[1]), let tankers = Int(cells[2]) else { return nil }
            return DailyTransits(date: date, total: total, tankers: tankers)
        }
        guard !days.isEmpty else { throw ServiceError.decoding }
        return days.sorted { $0.date < $1.date }
    }
}
