import Foundation

/// A result of searching for a company, index, fund, currency or coin.
struct SymbolMatch: Identifiable, Codable, Hashable, Sendable {
    var symbol: String
    var name: String
    var exchange: String
    /// "Equity", "ETF", "Index", "Currency", "Crypto", "Future"
    var kind: String
    var id: String { symbol }
}

/// What a company has reported to the SEC. Money is in `currency`, in whole units.
struct CompanyProfile: Codable, Hashable, Sendable {
    var symbol: String
    var name: String
    var industry: String
    var exchange: String
    var currency: String = "USD"
    /// Newest first.
    var annual: [FinancialPeriod]
    /// Newest first.
    var quarterly: [FinancialPeriod]
    /// Newest first.
    var filings: [CompanyFiling]
    var fetchedAt: Date
}

/// Nil where the company did not report the figure.
struct FinancialPeriod: Codable, Hashable, Identifiable, Sendable {
    /// "FY 2025", "Q3 2025"
    var label: String
    var end: Date
    var revenue: Double?
    var grossProfit: Double?
    var operatingIncome: Double?
    var netIncome: Double?
    var dilutedEPS: Double?
    var operatingCashFlow: Double?
    var capitalSpending: Double?
    var cash: Double?
    var debt: Double?
    var equity: Double?
    var sharesOutstanding: Double?
    var id: String { label }

    var freeCashFlow: Double? {
        guard let operatingCashFlow, let capitalSpending else { return nil }
        return operatingCashFlow - capitalSpending
    }
}

struct CompanyFiling: Codable, Hashable, Identifiable, Sendable {
    /// The SEC accession number.
    var id: String
    /// "10-K", "10-Q", "8-K"
    var form: String
    var title: String
    var filedAt: Date
    var url: URL?
}
