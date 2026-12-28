import Foundation

/// Company filings and reported figures from the SEC. No key needed.
struct CompanyClient: CompanyProviding {
    var http: HTTP = .shared

    /// The SEC asks every caller to say who they are.
    static let headers = ["User-Agent": "MonitorTheSituation/1.0 (+https://github.com/dg21032/monitor-the-situation)"]

    func company(symbol: String) async throws -> CompanyProfile {
        let ticker = try await ticker(for: symbol)
        let padded = Self.paddedCIK(ticker.cik)
        let submissionsData = try await fetch("https://data.sec.gov/submissions/CIK\(padded).json")

        // Funds and new registrants have filings but no facts file. Any other failure is a real one.
        var factsData: Data?
        do {
            factsData = try await fetch("https://data.sec.gov/api/xbrl/companyfacts/CIK\(padded).json")
        } catch ServiceError.badStatus(404) {
            factsData = nil
        }

        let facts = factsData
        let cik = ticker.cik
        // These files can be 10 MB, so they are decoded away from the main actor.
        return try await Task.detached(priority: .userInitiated) { () throws -> CompanyProfile in
            let company = try CompanyClient.decodeSubmissions(submissionsData, cik: cik)
            let financials = try facts.map { try CompanyClient.decodeFacts($0) } ?? CompanyFinancials()
            return CompanyProfile(symbol: symbol, name: company.name ?? ticker.title, industry: company.industry,
                                  exchange: company.exchange, currency: financials.currency,
                                  annual: financials.annual, quarterly: financials.quarterly,
                                  filings: company.filings, fetchedAt: .now)
        }.value
    }

    private func fetch(_ address: String) async throws -> Data {
        guard let url = URL(string: address) else { throw ServiceError.badURL }
        try await SECThrottle.shared.wait()
        return try await http.data(url, headers: Self.headers)
    }

    private func ticker(for symbol: String) async throws -> SECTicker {
        let key = Self.tickerKey(symbol)
        var map = await SECTickerCache.shared.current()
        if map == nil {
            let data = try await fetch("https://www.sec.gov/files/company_tickers.json")
            let decoded = try await Task.detached { try CompanyClient.decodeTickers(data) }.value
            await SECTickerCache.shared.store(decoded)
            map = decoded
        }
        guard let found = map?[key] else { throw ServiceError.noData }
        return found
    }

    // MARK: Tickers

    /// The SEC writes BRK.B as BRK-B.
    static func tickerKey(_ symbol: String) -> String {
        symbol.trimmingCharacters(in: .whitespaces).uppercased().replacingOccurrences(of: ".", with: "-")
    }

    static func paddedCIK(_ cik: Int) -> String { String(format: "%010d", cik) }

    static func decodeTickers(_ data: Data) throws -> [String: SECTicker] {
        guard let entries = try? JSONDecoder().decode([String: SECTickerEntry].self, from: data) else {
            throw ServiceError.decoding
        }
        var result: [String: SECTicker] = [:]
        for entry in entries.values {
            result[tickerKey(entry.ticker)] = SECTicker(cik: entry.cik_str, title: entry.title)
        }
        return result
    }

    // MARK: Filings

    private static let formTitles: [String: String] = [
        "10-K": "Annual report", "10-Q": "Quarterly report", "8-K": "Current report",
        "20-F": "Annual report, foreign issuer", "6-K": "Report from a foreign issuer",
        "DEF 14A": "Proxy statement", "S-1": "Registration statement", "4": "Insider transaction"
    ]

    static func filingURL(cik: Int, accession: String, document: String) -> URL? {
        let folder = accession.replacingOccurrences(of: "-", with: "")
        let file = document.isEmpty ? "\(accession)-index.htm" : document
        guard !folder.isEmpty, let path = file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://www.sec.gov/Archives/edgar/data/\(cik)/\(folder)/\(path)")
    }

    static func decodeSubmissions(_ data: Data, cik: Int) throws -> SECCompany {
        guard let response = try? JSONDecoder().decode(SECSubmissions.self, from: data) else {
            throw ServiceError.decoding
        }
        var filings: [CompanyFiling] = []
        if let recent = response.filings?.recent {
            let count = min(recent.accessionNumber.count, recent.filingDate.count, recent.form.count)
            for index in 0..<count {
                let form = recent.form[index]
                guard let title = formTitles[form], let day = SECDay.parse(recent.filingDate[index]) else { continue }
                let documents = recent.primaryDocument ?? []
                let document = index < documents.count ? documents[index] : ""
                let accession = recent.accessionNumber[index]
                filings.append(CompanyFiling(id: accession, form: form, title: title, filedAt: SECDay.date(day),
                                             url: filingURL(cik: cik, accession: accession, document: document)))
            }
        }
        return SECCompany(name: response.name, industry: response.sicDescription ?? "",
                          exchange: response.exchanges?.compactMap { $0 }.first ?? "",
                          filings: newest(filings))
    }

    /// The newest 40. Insider forms are limited to 15 so they cannot push the reports off the list.
    private static func newest(_ filings: [CompanyFiling]) -> [CompanyFiling] {
        let sorted = filings.sorted { (a: CompanyFiling, b: CompanyFiling) -> Bool in
            a.filedAt != b.filedAt ? a.filedAt > b.filedAt : a.id > b.id
        }
        var result: [CompanyFiling] = []
        var insiderCount = 0
        var seen = Set<String>()
        for filing in sorted where result.count < 40 {
            if filing.form == "4" {
                if insiderCount >= 15 { continue }
                insiderCount += 1
            }
            if seen.insert(filing.id).inserted { result.append(filing) }
        }
        return result
    }

    // MARK: Facts

    static func decodeFacts(_ data: Data) throws -> CompanyFinancials {
        guard let response = try? JSONDecoder().decode(SECFactsFile.self, from: data) else {
            throw ServiceError.decoding
        }
        return SECPeriods(response.concepts).financials()
    }
}

struct SECTicker: Equatable, Sendable {
    var cik: Int
    var title: String
}

struct SECCompany: Sendable {
    var name: String?
    var industry: String
    var exchange: String
    var filings: [CompanyFiling]
}

struct CompanyFinancials: Sendable {
    var currency = "USD"
    /// Newest first.
    var annual: [FinancialPeriod] = []
    /// Newest first.
    var quarterly: [FinancialPeriod] = []
}

/// At most ten requests a second, which is the SEC's limit.
private actor SECThrottle {
    static let shared = SECThrottle()
    private var next = Date.distantPast

    func wait() async throws {
        let now = Date.now
        let slot = max(now, next)
        next = slot.addingTimeInterval(0.11)
        let delay = slot.timeIntervalSince(now)
        if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
    }
}

private actor SECTickerCache {
    static let shared = SECTickerCache()
    private var map: [String: SECTicker]?
    private var loadedAt = Date.distantPast

    func current() -> [String: SECTicker]? {
        Date.now.timeIntervalSince(loadedAt) < 86_400 ? map : nil
    }

    func store(_ new: [String: SECTicker]) {
        map = new
        loadedAt = .now
    }
}

private struct SECTickerEntry: Decodable {
    var cik_str: Int
    var ticker: String
    var title: String
}

private struct SECSubmissions: Decodable {
    struct Filings: Decodable { var recent: Recent? }
    struct Recent: Decodable {
        var accessionNumber: [String]
        var filingDate: [String]
        var form: [String]
        var primaryDocument: [String]?
    }
    var name: String?
    var sicDescription: String?
    var exchanges: [String?]?
    var filings: Filings?
}
