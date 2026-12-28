import Foundation

/// Calendar days as whole numbers since 1970, which is all that filing dates need.
enum SECDay {
    /// "2025-09-27"
    static func parse(_ text: String) -> Int? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        let month = parts[1]
        let year = month <= 2 ? parts[0] - 1 : parts[0]
        let era = year / 400
        let yearOfEra = year - era * 400
        let shifted = month > 2 ? month - 3 : month + 9
        let dayOfYear = (153 * shifted + 2) / 5 + parts[2] - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// Noon UTC, so the date reads the same across American time zones.
    static func date(_ day: Int) -> Date { Date(timeIntervalSince1970: Double(day) * 86_400 + 43_200) }

    static func year(_ day: Int) -> Int {
        let z = day + 719_468
        let era = z / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shifted = (5 * dayOfYear + 2) / 153
        return yearOfEra + era * 400 + (shifted >= 10 ? 1 : 0)
    }
}

struct SECRawFact: Decodable, Sendable {
    var start: String?
    var end: String?
    var val: Double?
    var form: String?
    var filed: String?
    var fy: Int?
    var fp: String?
}

/// The company facts file, keeping only the concepts the app reads. Keys look like "us-gaap/Revenues".
struct SECFactsFile: Decodable {
    var concepts: [String: [String: [SECRawFact]]]

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ text: String) { stringValue = text }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    private struct Concept: Decodable { var units: [String: [SECRawFact]]? }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Key.self)
        let facts = try root.nestedContainer(keyedBy: Key.self, forKey: Key("facts"))
        var result: [String: [String: [SECRawFact]]] = [:]
        for taxonomy in facts.allKeys {
            let container = try facts.nestedContainer(keyedBy: Key.self, forKey: taxonomy)
            for concept in container.allKeys {
                let name = "\(taxonomy.stringValue)/\(concept.stringValue)"
                guard SECConcepts.wanted.contains(name) else { continue }
                if let units = (try? container.decode(Concept.self, forKey: concept))?.units {
                    result[name] = units
                }
            }
        }
        concepts = result
    }
}

/// Names to look for, best first. Companies change which one they use over the years.
enum SECConcepts {
    static let revenue = gaap("Revenues", "RevenueFromContractWithCustomerExcludingAssessedTax",
                              "RevenueFromContractWithCustomerIncludingAssessedTax", "SalesRevenueNet") + ifrs("Revenue")
    static let grossProfit = gaap("GrossProfit") + ifrs("GrossProfit")
    static let operatingIncome = gaap("OperatingIncomeLoss") + ifrs("ProfitLossFromOperatingActivities")
    static let netIncome = gaap("NetIncomeLoss", "ProfitLoss") + ifrs("ProfitLossAttributableToOwnersOfParent", "ProfitLoss")
    static let dilutedEPS = gaap("EarningsPerShareDiluted", "EarningsPerShareBasicAndDiluted") + ifrs("DilutedEarningsLossPerShare")
    static let operatingCashFlow = gaap("NetCashProvidedByUsedInOperatingActivities",
                                        "NetCashProvidedByUsedInOperatingActivitiesContinuingOperations")
        + ifrs("CashFlowsFromUsedInOperatingActivities")
    static let capitalSpending = gaap("PaymentsToAcquirePropertyPlantAndEquipment", "PaymentsToAcquireProductiveAssets")
        + ifrs("PurchaseOfPropertyPlantAndEquipmentClassifiedAsInvestingActivities")
    static let cash = gaap("CashAndCashEquivalentsAtCarryingValue",
                           "CashCashEquivalentsRestrictedCashAndRestrictedCashEquivalents") + ifrs("CashAndCashEquivalents")
    static let equity = gaap("StockholdersEquity", "StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest")
        + ifrs("EquityAttributableToOwnersOfParent", "Equity")

    static let longDebtNoncurrent = gaap("LongTermDebtNoncurrent", "LongTermDebtAndCapitalLeaseObligations")
    static let longDebtCurrent = gaap("LongTermDebtCurrent", "LongTermDebtAndCapitalLeaseObligationsCurrent")
    /// Includes short-term borrowings and the current part of long-term debt.
    static let allCurrentDebt = gaap("DebtCurrent")
    static let shortBorrowings = gaap("ShortTermBorrowings", "CommercialPaper")
    /// Includes the current part.
    static let longDebtTotal = gaap("LongTermDebt") + ifrs("Borrowings")

    static let coverShares = ["dei/EntityCommonStockSharesOutstanding"]
    static let balanceShares = gaap("CommonStockSharesOutstanding")

    static let wanted: Set<String> = Set([
        revenue, grossProfit, operatingIncome, netIncome, dilutedEPS, operatingCashFlow, capitalSpending, cash, equity,
        longDebtNoncurrent, longDebtCurrent, allCurrentDebt, shortBorrowings, longDebtTotal, coverShares, balanceShares
    ].flatMap { $0 })

    private static func gaap(_ names: String...) -> [String] { names.map { "us-gaap/\($0)" } }
    private static func ifrs(_ names: String...) -> [String] { names.map { "ifrs-full/\($0)" } }
}

/// Turns the facts into annual and quarterly periods. A figure that cannot be established stays nil.
struct SECPeriods {
    private struct Fact {
        var start: Int?
        var end: Int
        var value: Double
        var form: String
        var filed: String
        var fy: Int?
        var fp: String?
        var days: Int? { start.map { end - $0 } }
    }

    private static let annualForms: Set<String> = ["10-K", "10-K/A", "20-F", "20-F/A", "40-F", "40-F/A"]
    private static let allForms: Set<String> = annualForms.union(["10-Q", "10-Q/A", "6-K", "6-K/A"])
    private static let yearDays = 350...380
    private static let quarterDays = 80...100

    let currency: String
    private var facts: [String: [Fact]] = [:]

    init(_ concepts: [String: [String: [SECRawFact]]]) {
        currency = Self.reportingCurrency(concepts)
        let units = [currency, "\(currency)/shares", "shares"]
        for (name, byUnit) in concepts {
            let chosen = units.flatMap { byUnit[$0] ?? [] }
            facts[name] = chosen.compactMap { (item: SECRawFact) -> Fact? in
                guard let endText = item.end, let end = SECDay.parse(endText), let value = item.val,
                      let form = item.form, Self.allForms.contains(form) else { return nil }
                return Fact(start: item.start.flatMap { SECDay.parse($0) }, end: end, value: value,
                            form: form, filed: item.filed ?? "", fy: item.fy, fp: item.fp)
            }
        }
    }

    /// The currency with the newest figures, then the most of them. A one-year dollar translation loses.
    private static func reportingCurrency(_ concepts: [String: [String: [SECRawFact]]]) -> String {
        var latest: [String: String] = [:]
        var count: [String: Int] = [:]
        for name in SECConcepts.revenue + SECConcepts.netIncome {
            for (unit, items) in concepts[name] ?? [:] where unit.count == 3 {
                count[unit, default: 0] += items.count
                for item in items { latest[unit] = max(latest[unit] ?? "", item.end ?? "") }
            }
        }
        let newestYear = latest.values.map { String($0.prefix(4)) }.max() ?? ""
        let current = count.keys.filter { String((latest[$0] ?? "").prefix(4)) == newestYear }
        let ranked = current.sorted { (a: String, b: String) -> Bool in
            let x = count[a] ?? 0
            let y = count[b] ?? 0
            return x != y ? x > y : a > b
        }
        return ranked.first ?? "USD"
    }

    func financials() -> CompanyFinancials {
        let flows = SECConcepts.revenue + SECConcepts.netIncome + SECConcepts.operatingIncome + SECConcepts.operatingCashFlow
        let all = flows.flatMap { facts[$0] ?? [] }
        let yearEnds = distinct(all.filter { Self.annualForms.contains($0.form) && Self.yearDays.contains($0.days ?? 0) }.map(\.end))
        let quarterEnds = distinct(all.filter { Self.quarterDays.contains($0.days ?? 0) }.map(\.end) + yearEnds)
        let offset = fiscalOffset(yearEnds, all)

        var annual: [FinancialPeriod] = []
        for end in yearEnds where annual.count < 5 {
            let label = "FY \(SECDay.year(end - 7) + offset)"
            keep(period(label: label, end: end, isQuarter: false, yearEnds: yearEnds), to: &annual)
        }
        var quarterly: [FinancialPeriod] = []
        for end in quarterEnds where quarterly.count < 8 {
            guard let label = quarterLabel(end, yearEnds: yearEnds, offset: offset, all: all) else { continue }
            keep(period(label: label, end: end, isQuarter: true, yearEnds: yearEnds), to: &quarterly)
        }
        return CompanyFinancials(currency: currency, annual: annual, quarterly: quarterly)
    }

    /// Skips periods with no income or cash flow figure, and repeated labels.
    private func keep(_ period: FinancialPeriod, to list: inout [FinancialPeriod]) {
        let flows = [period.revenue, period.grossProfit, period.operatingIncome, period.netIncome,
                     period.dilutedEPS, period.operatingCashFlow, period.capitalSpending]
        guard flows.contains(where: { $0 != nil }), !list.contains(where: { $0.label == period.label }) else { return }
        list.append(period)
    }

    /// Newest first, with dates a few days apart counted once.
    private func distinct(_ ends: [Int]) -> [Int] {
        var result: [Int] = []
        for end in ends.sorted(by: >) {
            if let last = result.last, last - end <= 6 { continue }
            result.append(end)
        }
        return result
    }

    // MARK: Labels

    /// A filing made soon after the period it covers. Later filings repeat old periods under their own year.
    private func original(_ end: Int, _ all: [Fact]) -> Fact? {
        all.first { fact in
            guard abs(fact.end - end) <= 3, fact.fy != nil, let filed = SECDay.parse(fact.filed) else { return false }
            return filed - fact.end >= 0 && filed - fact.end <= 120
        }
    }

    /// Companies whose year ends early in a calendar year often name it for the year before.
    private func fiscalOffset(_ yearEnds: [Int], _ all: [Fact]) -> Int {
        let yearly = all.filter { Self.annualForms.contains($0.form) && $0.fp == "FY" }
        for end in yearEnds {
            if let fy = original(end, yearly)?.fy {
                return min(1, max(-1, fy - SECDay.year(end - 7)))
            }
        }
        return 0
    }

    private func quarterLabel(_ end: Int, yearEnds: [Int], offset: Int, all: [Fact]) -> String? {
        guard let newest = yearEnds.first else {
            guard let fact = original(end, all), let fy = fact.fy, let fp = fact.fp, fp.hasPrefix("Q") else { return nil }
            return "\(fp) \(fy)"
        }
        var yearEnd = yearEnds.last { $0 >= end - 7 } ?? newest
        while yearEnd < end - 7 { yearEnd += 365 }
        while yearEnd - end > 330 { yearEnd -= 365 }
        let number = 4 - Int((Double(yearEnd - end) / 91.31).rounded())
        return "Q\(min(4, max(1, number))) \(SECDay.year(yearEnd - 7) + offset)"
    }

    // MARK: Figures

    private func period(label: String, end: Int, isQuarter: Bool, yearEnds: [Int]) -> FinancialPeriod {
        let isYearEnd = yearEnds.contains { abs($0 - end) <= 3 }
        func flow(_ names: [String]) -> Double? {
            isQuarter ? quarter(names, end, isYearEnd: isYearEnd) : duration(names, end, Self.yearDays, Self.annualForms)
        }
        let eps = duration(SECConcepts.dilutedEPS, end, isQuarter ? Self.quarterDays : Self.yearDays,
                           isQuarter ? Self.allForms : Self.annualForms)
        var revenue = flow(SECConcepts.revenue)
        var capital = flow(SECConcepts.capitalSpending)
        // A negative result here means the subtraction mixed restated and original figures.
        if let value = revenue, isQuarter, value < 0 { revenue = nil }
        if let value = capital, isQuarter, value < 0 { capital = nil }
        return FinancialPeriod(label: label, end: SECDay.date(end), revenue: revenue,
                               grossProfit: flow(SECConcepts.grossProfit),
                               operatingIncome: flow(SECConcepts.operatingIncome),
                               netIncome: flow(SECConcepts.netIncome), dilutedEPS: eps,
                               operatingCashFlow: flow(SECConcepts.operatingCashFlow), capitalSpending: capital,
                               cash: instant(SECConcepts.cash, end), debt: debt(end),
                               equity: instant(SECConcepts.equity, end), sharesOutstanding: shares(end))
    }

    private func latest(_ items: [Fact]) -> Fact? { items.max { $0.filed < $1.filed } }

    private func duration(_ names: [String], _ end: Int, _ length: ClosedRange<Int>, _ forms: Set<String>) -> Double? {
        for name in names {
            let matching = (facts[name] ?? []).filter { fact in
                abs(fact.end - end) <= 3 && length.contains(fact.days ?? 0) && forms.contains(fact.form)
            }
            if let fact = latest(matching) { return fact.value }
        }
        return nil
    }

    /// A reported quarter if there is one. Otherwise the difference of two totals that start on the same day,
    /// and for the fourth quarter the year less the other three.
    private func quarter(_ names: [String], _ end: Int, isYearEnd: Bool) -> Double? {
        if let value = duration(names, end, Self.quarterDays, Self.allForms) { return value }
        for name in names {
            if let value = difference(facts[name] ?? [], end) { return value }
            if isYearEnd, let value = remainder(facts[name] ?? [], end) { return value }
        }
        return nil
    }

    private func difference(_ items: [Fact], _ end: Int) -> Double? {
        let totals = items.filter { abs($0.end - end) <= 3 && ($0.days ?? 0) > Self.quarterDays.upperBound }
        let starts = Set(totals.compactMap(\.start)).sorted(by: >)
        for start in starts {
            let earlier = items.filter { fact in
                guard let other = fact.start else { return false }
                return abs(other - start) <= 5 && Self.quarterDays.contains(end - fact.end)
            }
            if let total = latest(totals.filter { $0.start == start }), let part = latest(earlier) {
                return total.value - part.value
            }
        }
        return nil
    }

    private func remainder(_ items: [Fact], _ end: Int) -> Double? {
        let years = items.filter { abs($0.end - end) <= 3 && Self.yearDays.contains($0.days ?? 0) && Self.annualForms.contains($0.form) }
        guard let year = latest(years), let start = year.start else { return nil }
        let inside = items.filter { fact in
            guard let other = fact.start, Self.quarterDays.contains(fact.end - other) else { return false }
            return other >= start - 7 && fact.end < end - 40
        }
        let ends = distinct(inside.map(\.end))
        guard ends.count == 3 else { return nil }
        let parts = ends.compactMap { quarterEnd in latest(inside.filter { abs($0.end - quarterEnd) <= 6 })?.value }
        guard parts.count == 3 else { return nil }
        return year.value - parts.reduce(0, +)
    }

    private func instant(_ names: [String], _ end: Int) -> Double? {
        for name in names {
            let matching = (facts[name] ?? []).filter { $0.start == nil && abs($0.end - end) <= 3 }
            if let fact = latest(matching) { return fact.value }
        }
        return nil
    }

    /// Long-term plus current debt. Short-term borrowing alone is not the whole picture, so that gives nil.
    private func debt(_ end: Int) -> Double? {
        let short = instant(SECConcepts.shortBorrowings, end) ?? 0
        if let long = instant(SECConcepts.longDebtNoncurrent, end) {
            let current = instant(SECConcepts.allCurrentDebt, end)
                ?? (instant(SECConcepts.longDebtCurrent, end) ?? 0) + short
            return long + current
        }
        if let total = instant(SECConcepts.longDebtTotal, end) {
            // IFRS borrowings already include the short-term part.
            return total + short
        }
        return nil
    }

    /// The cover page count is dated a few weeks after the period closes.
    private func shares(_ end: Int) -> Double? {
        for name in SECConcepts.coverShares {
            let after = (facts[name] ?? []).filter { $0.end > end && $0.end - end <= 75 }
            if let first = after.map(\.end).min(), let fact = latest(after.filter { $0.end == first }) { return fact.value }
        }
        return instant(SECConcepts.balanceShares, end)
    }
}
