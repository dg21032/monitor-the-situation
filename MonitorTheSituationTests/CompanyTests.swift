import XCTest
@testable import MonitorTheSituation

final class CompanyTests: XCTestCase {
    private func fact(_ start: String?, _ end: String, _ val: Double, _ form: String, _ filed: String,
                      _ fy: Int = 2025, _ fp: String = "FY") -> String {
        let from = start.map { "\"start\":\"\($0)\"," } ?? ""
        return "{\(from)\"end\":\"\(end)\",\"val\":\(val),\"form\":\"\(form)\",\"filed\":\"\(filed)\",\"fy\":\(fy),\"fp\":\"\(fp)\"}"
    }

    private func concept(_ name: String, _ unit: String, _ facts: [String]) -> String {
        "\"\(name)\":{\"label\":\"x\",\"units\":{\"\(unit)\":[\(facts.joined(separator: ","))]}}"
    }

    /// A September year end. Revenue changes concept, and cash flow is only reported year to date.
    private func financials() throws -> CompanyFinancials {
        let oldRevenue = concept("SalesRevenueNet", "USD", [
            fact("2022-10-02", "2023-09-30", 380, "10-K", "2023-11-03", 2023)
        ])
        let revenue = concept("RevenueFromContractWithCustomerExcludingAssessedTax", "USD", [
            fact("2023-10-01", "2024-09-28", 390, "10-K", "2024-11-01", 2024),
            fact("2023-10-01", "2024-09-28", 391, "10-K", "2025-10-31"),
            fact("2024-09-29", "2025-09-27", 420, "10-K", "2025-10-31"),
            fact("2024-09-29", "2024-12-28", 124, "10-Q", "2025-01-31", 2025, "Q1"),
            fact("2024-12-29", "2025-03-29", 95, "10-Q", "2025-05-02", 2025, "Q2"),
            fact("2025-03-30", "2025-06-28", 94, "10-Q", "2025-08-01", 2025, "Q3"),
            fact("2024-09-29", "2025-06-28", 313, "10-Q", "2025-08-01", 2025, "Q3")
        ])
        let cashFlow = concept("NetCashProvidedByUsedInOperatingActivities", "USD", [
            fact("2024-09-29", "2024-12-28", 30, "10-Q", "2025-01-31", 2025, "Q1"),
            fact("2024-09-29", "2025-03-29", 54, "10-Q", "2025-05-02", 2025, "Q2"),
            fact("2024-09-29", "2025-06-28", 82, "10-Q", "2025-08-01", 2025, "Q3"),
            fact("2024-09-29", "2025-09-27", 111, "10-K", "2025-10-31")
        ])
        let eps = concept("EarningsPerShareDiluted", "USD/shares", [
            fact("2024-09-29", "2025-09-27", 6, "10-K", "2025-10-31"),
            fact("2024-09-29", "2024-12-28", 2, "10-Q", "2025-01-31", 2025, "Q1"),
            fact("2025-03-30", "2025-06-28", 1.5, "10-Q", "2025-08-01", 2025, "Q3")
        ])
        let longDebt = concept("LongTermDebtNoncurrent", "USD", [fact(nil, "2025-09-27", 80, "10-K", "2025-10-31")])
        let currentDebt = concept("LongTermDebtCurrent", "USD", [fact(nil, "2025-09-27", 12, "10-K", "2025-10-31")])
        let paper = concept("CommercialPaper", "USD", [
            fact(nil, "2025-09-27", 8, "10-K", "2025-10-31"),
            fact(nil, "2024-09-28", 9, "10-K", "2024-11-01", 2024)
        ])
        let shares = concept("EntityCommonStockSharesOutstanding", "shares", [
            fact(nil, "2025-10-17", 1000, "10-K", "2025-10-31")
        ])
        let gaap = [oldRevenue, revenue, cashFlow, eps, longDebt, currentDebt, paper].joined(separator: ",")
        let json = "{\"cik\":1,\"facts\":{\"dei\":{\(shares)},\"us-gaap\":{\(gaap)}}}"
        return try CompanyClient.decodeFacts(Data(json.utf8))
    }

    func testAnnualMergesConceptsAndTakesLatestFiled() throws {
        let annual = try financials().annual
        XCTAssertEqual(annual.map(\.label), ["FY 2025", "FY 2024", "FY 2023"])
        XCTAssertEqual(annual.map(\.revenue), [420, 391, 380])
        XCTAssertEqual(annual.first?.operatingCashFlow, 111)
        XCTAssertEqual(annual.first?.dilutedEPS, 6)
        XCTAssertNil(annual.first?.netIncome)
    }

    func testQuartersDeriveFourthQuarterAndYearToDateCashFlow() throws {
        let quarterly = try financials().quarterly
        XCTAssertEqual(quarterly.map(\.label), ["Q4 2025", "Q3 2025", "Q2 2025", "Q1 2025"])
        XCTAssertEqual(quarterly.map(\.revenue), [107, 94, 95, 124])
        XCTAssertEqual(quarterly.map(\.operatingCashFlow), [29, 28, 24, 30])
        // Per-share figures are never derived.
        XCTAssertEqual(quarterly.map(\.dilutedEPS), [nil, 1.5, nil, 2])
    }

    func testBalanceSheetAndShares() throws {
        let annual = try financials().annual
        XCTAssertEqual(annual.first?.debt, 100)
        XCTAssertEqual(annual.first?.sharesOutstanding, 1000)
        // Short-term borrowing alone is not total debt.
        XCTAssertNil(annual.dropFirst().first?.debt)
    }

    func testFiscalYearNamedForTheYearBefore() throws {
        let revenue = concept("Revenues", "USD", [
            fact("2024-02-04", "2025-02-01", 100, "10-K", "2025-03-20", 2024),
            fact("2025-02-02", "2025-05-03", 26, "10-Q", "2025-06-01", 2025, "Q1")
        ])
        let result = try CompanyClient.decodeFacts(Data("{\"facts\":{\"us-gaap\":{\(revenue)}}}".utf8))
        XCTAssertEqual(result.annual.map(\.label), ["FY 2024"])
        XCTAssertEqual(result.quarterly.map(\.label), ["Q1 2025"])
    }

    func testReportingCurrencyForForeignFiler() throws {
        let json = """
        {"facts":{"ifrs-full":{"Revenue":{"units":{
        "EUR":[\(fact("2023-01-01", "2023-12-31", 90, "20-F", "2024-03-01", 2023)),
               \(fact("2024-01-01", "2024-12-31", 100, "20-F", "2025-03-01", 2024))],
        "USD":[\(fact("2024-01-01", "2024-12-31", 108, "20-F", "2025-03-01", 2024))]}}}}}
        """
        let result = try CompanyClient.decodeFacts(Data(json.utf8))
        XCTAssertEqual(result.currency, "EUR")
        XCTAssertEqual(result.annual.map(\.revenue), [100, 90])
    }

    func testFilingsAndURLs() throws {
        let json = """
        {"name":"Example Inc.","sicDescription":"Computers","exchanges":[null,"Nasdaq"],"filings":{"recent":{
        "accessionNumber":["0000320193-25-000079","0000320193-25-000080","0000320193-25-000081"],
        "filingDate":["2025-10-31","2025-11-04","2025-11-05"],
        "form":["10-K","4","144"],
        "primaryDocument":["aapl-20250927.htm","xslF345X05/form4.xml",""]}}}
        """
        let company = try CompanyClient.decodeSubmissions(Data(json.utf8), cik: 320193)
        XCTAssertEqual(company.exchange, "Nasdaq")
        XCTAssertEqual(company.filings.map(\.form), ["4", "10-K"])
        XCTAssertEqual(company.filings.last?.title, "Annual report")
        XCTAssertEqual(company.filings.last?.url?.absoluteString,
                       "https://www.sec.gov/Archives/edgar/data/320193/000032019325000079/aapl-20250927.htm")
        XCTAssertEqual(company.filings.first?.url?.absoluteString,
                       "https://www.sec.gov/Archives/edgar/data/320193/000032019325000080/xslF345X05/form4.xml")
        XCTAssertEqual(CompanyClient.filingURL(cik: 1, accession: "0000000001-25-000001", document: "")?.absoluteString,
                       "https://www.sec.gov/Archives/edgar/data/1/000000000125000001/0000000001-25-000001-index.htm")
    }

    func testTickerMapping() throws {
        let json = #"{"0":{"cik_str":1067983,"ticker":"BRK-B","title":"BERKSHIRE HATHAWAY INC"}}"#
        let map = try CompanyClient.decodeTickers(Data(json.utf8))
        XCTAssertEqual(map[CompanyClient.tickerKey("brk.b")]?.cik, 1067983)
        XCTAssertEqual(CompanyClient.paddedCIK(1067983), "0001067983")
    }

    func testSearchDecoding() throws {
        let json = """
        {"quotes":[{"symbol":"AAPL","shortname":"Apple","longname":"Apple Inc.","exchDisp":"NASDAQ","quoteType":"EQUITY"},
        {"symbol":"BTC-USD","shortname":"Bitcoin USD","quoteType":"CRYPTOCURRENCY"},{"name":"no symbol"}]}
        """
        let matches = try SymbolSearchClient.decode(Data(json.utf8))
        XCTAssertEqual(matches.map(\.symbol), ["AAPL", "BTC-USD"])
        XCTAssertEqual(matches.first?.name, "Apple Inc.")
        XCTAssertEqual(matches.map(\.kind), ["Equity", "Crypto"])
    }

    func testBarsSkipRowsWithNulls() throws {
        let json = """
        {"chart":{"result":[{"meta":{"regularMarketPrice":12},"timestamp":[100,200,300],
        "indicators":{"quote":[{"open":[10,null,11],"high":[12,12,13],"low":[9,9,10],
        "close":[11,11,12],"volume":[500,600,700]}]}}]}}
        """
        let quote = try MarketClient.decodeYahoo(Data(json.utf8), symbol: "EX", range: .fiveYears)
        XCTAssertEqual(quote.bars?.map(\.volume), [500, 700])
        XCTAssertEqual(quote.points.count, 3)
    }

    func testTrailingEarningsRollForwardFromTheLastYear() {
        func period(_ label: String, _ daysAgo: Double, _ eps: Double?) -> FinancialPeriod {
            FinancialPeriod(label: label, end: Date(timeIntervalSince1970: 1_800_000_000 - daysAgo * 86_400), dilutedEPS: eps)
        }
        let annual = [period("FY 2025", 91, 6)]
        let quarterly = [period("Q1 2026", 0, 2.5), period("Q4 2025", 91, nil), period("Q1 2025", 364, 2)]
        XCTAssertEqual(CompanyFigures.trailingEPS(annual: annual, quarterly: quarterly)?.value, 6.5)
        XCTAssertNil(CompanyFigures.trailingEPS(annual: annual, quarterly: [quarterly[0]]))
    }

    func testCompactMoney() {
        XCTAssertEqual(CompactMoney.text(391_000_000_000), "391.0B")
        XCTAssertEqual(CompactMoney.text(-24_700_000), "−24.7M")
        XCTAssertEqual(CompactMoney.text(999_999), "1.0M")
        XCTAssertEqual(CompactMoney.text(950), "950")
    }
}

final class ContactIdentityTests: XCTestCase {
    func testOnlyAValidAddressIsSent() {
        XCTAssertEqual(ContactIdentity.userAgent(email: "name@example.com"), "MonitorTheSituation/1.0 (name@example.com)")
        for bad in ["", "name", "name@", "a b@example.com", "x@example.com\r\nHost: y"] {
            XCTAssertFalse(ContactIdentity.isValid(bad), bad)
            XCTAssertTrue(ContactIdentity.userAgent(email: bad).contains("github.com"))
        }
    }
}
