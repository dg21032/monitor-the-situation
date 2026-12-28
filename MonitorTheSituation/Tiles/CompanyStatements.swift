import SwiftUI
import Charts

private enum Statement: String, CaseIterable, Identifiable {
    case income = "Income", cashFlow = "Cash flow", balance = "Balance"
    var id: String { rawValue }

    var lines: [StatementLine] {
        switch self {
        case .income:
            [StatementLine(name: "Revenue", figure: \.revenue),
             StatementLine(name: "Gross profit", figure: \.grossProfit),
             StatementLine(name: "Operating income", figure: \.operatingIncome),
             StatementLine(name: "Net income", figure: \.netIncome),
             StatementLine(name: "Diluted EPS", figure: \.dilutedEPS, isPerShare: true)]
        case .cashFlow:
            [StatementLine(name: "Operating cash flow", figure: \.operatingCashFlow),
             StatementLine(name: "Capital spending", figure: \.capitalSpending),
             StatementLine(name: "Free cash flow", figure: \.freeCashFlow)]
        case .balance:
            [StatementLine(name: "Cash", figure: \.cash),
             StatementLine(name: "Debt", figure: \.debt),
             StatementLine(name: "Equity", figure: \.equity),
             StatementLine(name: "Shares outstanding", figure: \.sharesOutstanding)]
        }
    }
}

private struct StatementLine: Identifiable {
    let name: String
    let figure: KeyPath<FinancialPeriod, Double?>
    var isPerShare = false
    var id: String { name }

    func text(_ period: FinancialPeriod) -> String {
        guard let value = period[keyPath: figure] else { return "n/a" }
        return isPerShare ? String(format: "%.2f", value) : CompactMoney.text(value)
    }

    func spoken(_ period: FinancialPeriod) -> String {
        "\(name), \(period.label), \(period[keyPath: figure] == nil ? "not reported" : text(period))"
    }
}

/// The three statements by year or quarter, newest first.
struct CompanyStatements: View {
    let profile: CompanyProfile
    @State private var statement: Statement = .income
    @State private var isQuarterly = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var rowHeight: CGFloat = 36
    @ScaledMetric(relativeTo: .caption) private var labelWidth: CGFloat = 120
    @ScaledMetric(relativeTo: .caption) private var columnWidth: CGFloat = 80

    init(profile: CompanyProfile) {
        self.profile = profile
    }

    private var periods: [FinancialPeriod] { isQuarterly ? profile.quarterly : profile.annual }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            CompanySectionTitle(text: "Financials")
            pickers
            Text("Amounts in \(profile.currency). n/a means not reported.")
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
            if periods.isEmpty {
                Text(isQuarterly ? "No quarterly figures on file." : "No annual figures on file.")
                    .font(.mtsBody)
                    .foregroundStyle(Theme.muted)
            } else if typeSize.isAccessibilitySize {
                stacked
            } else {
                table
            }
        }
    }

    private var pickers: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            Picker("Statement", selection: $statement) {
                ForEach(Statement.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)
            Picker("Period", selection: $isQuarterly) {
                Text("Year").tag(false)
                Text("Quarter").tag(true)
            }
            .pickerStyle(.segmented)
        }
    }

    /// Labels stay put while the periods scroll.
    private var table: some View {
        HStack(alignment: .top, spacing: 0) {
            labels
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(periods) { period in
                        column(period)
                    }
                }
            }
        }
        .background(Theme.surface)
        .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: rowHeight)
            Hairline()
            ForEach(statement.lines) { line in
                Text(line.name)
                    .font(.mtsCaption)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 8)
                    .frame(width: labelWidth, height: rowHeight, alignment: .leading)
                Hairline()
            }
        }
        .frame(width: labelWidth)
        .accessibilityHidden(true)
    }

    private func column(_ period: FinancialPeriod) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(period.label)
                .font(.mtsData)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 8)
                .frame(width: columnWidth, height: rowHeight, alignment: .trailing)
            Hairline()
            ForEach(statement.lines) { line in
                Text(line.text(period))
                    .font(.mtsData)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 8)
                    .frame(width: columnWidth, height: rowHeight, alignment: .trailing)
                    .accessibilityLabel(line.spoken(period))
                Hairline()
            }
        }
        .frame(width: columnWidth)
    }

    /// At the largest text sizes a table is unreadable, so each period is a list.
    private var stacked: some View {
        LazyVStack(alignment: .leading, spacing: Theme.gap) {
            ForEach(periods) { period in
                VStack(alignment: .leading, spacing: 4) {
                    Text(period.label).font(.mtsHeadline).foregroundStyle(Theme.ink)
                    ForEach(statement.lines) { line in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(line.name).font(.mtsCaption).foregroundStyle(Theme.muted)
                            Text(line.text(period)).font(.mtsData).foregroundStyle(Theme.ink)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(line.spoken(period))
                    }
                    Hairline()
                }
            }
        }
    }
}

/// Revenue and net income by fiscal year, oldest on the left. Losses hang below zero.
struct CompanyBars: View {
    let profile: CompanyProfile

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            chart("Revenue", \.revenue)
            chart("Net income", \.netIncome)
        }
    }

    @ViewBuilder private func chart(_ title: String, _ figure: KeyPath<FinancialPeriod, Double?>) -> some View {
        let periods = Array(profile.annual.reversed()).filter { $0[keyPath: figure] != nil }
        if !periods.isEmpty {
            CompanySectionTitle(text: "\(title) by year")
            Chart {
                ForEach(periods) { period in
                    BarMark(x: .value("Year", period.label), y: .value(title, period[keyPath: figure] ?? 0))
                        .foregroundStyle((period[keyPath: figure] ?? 0) < 0 ? Theme.down : Theme.ink)
                        .accessibilityLabel(period.label)
                        .accessibilityValue(CompactMoney.text(period[keyPath: figure] ?? 0))
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text(CompactMoney.text(amount)).font(.mtsData).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel().font(.mtsData).foregroundStyle(Theme.muted)
                }
            }
            .frame(height: 140)
        }
    }
}

struct CompanyFilings: View {
    let filings: [CompanyFiling]
    @Environment(\.openURL) private var openURL

    init(filings: [CompanyFiling]) {
        self.filings = filings
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            CompanySectionTitle(text: "Filings")
            if filings.isEmpty {
                Text("No recent filings.").font(.mtsBody).foregroundStyle(Theme.muted)
                    .padding(.top, Theme.gap)
            }
            ForEach(filings) { filing in
                row(filing)
                Hairline()
            }
        }
    }

    private func row(_ filing: CompanyFiling) -> some View {
        let date = filing.filedAt.formatted(date: .abbreviated, time: .omitted)
        return Button {
            if let url = filing.url { openURL(url) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(filing.title).font(.mtsBody).foregroundStyle(Theme.ink)
                Text("Form \(filing.form), \(date)").font(.mtsData).foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(filing.url == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(filing.title), form \(filing.form), \(date)")
        .accessibilityAddTraits(.isLink)
        .accessibilityAction {
            if let url = filing.url { openURL(url) }
        }
    }
}
