import SwiftUI
import Charts

/// Short money and count figures: 391.0B, 24.7M.
enum CompactMoney {
    static func text(_ value: Double) -> String {
        let size = abs(value)
        let sign = value < 0 ? "−" : ""
        let units: [(limit: Double, suffix: String)] = [(1e12, "T"), (1e9, "B"), (1e6, "M"), (1e3, "K")]
        for unit in units where size >= unit.limit * 0.99995 {
            return sign + String(format: "%.1f", size / unit.limit) + unit.suffix
        }
        return sign + String(format: "%.0f", size)
    }
}

/// Ratios worked out from reported figures. Each returns nil when an input is missing or out of date.
enum CompanyFigures {
    private static let day: TimeInterval = 86_400

    /// Diluted EPS for the latest four quarters. Fourth quarters rarely report EPS, so after a year end this is
    /// the annual figure, moved forward by each later quarter less the same quarter a year before.
    static func trailingEPS(annual: [FinancialPeriod], quarterly: [FinancialPeriod]) -> (value: Double, end: Date)? {
        guard let year = annual.first, let yearEPS = year.dilutedEPS else { return nil }
        let newer = quarterly.filter { $0.end.timeIntervalSince(year.end) > 7 * day }
        guard let latest = newer.first else { return (yearEPS, year.end) }
        let expected = Int((latest.end.timeIntervalSince(year.end) / (91.31 * day)).rounded())
        guard newer.count == expected, expected <= 3 else { return nil }
        var total = yearEPS
        for quarter in newer {
            let wanted = quarter.end.addingTimeInterval(-365 * day)
            let before = quarterly.first { abs($0.end.timeIntervalSince(wanted)) <= 10 * day }
            guard let now = quarter.dilutedEPS, let then = before?.dilutedEPS else { return nil }
            total += now - then
        }
        return (total, latest.end)
    }

    static func latestPeriod(_ profile: CompanyProfile) -> FinancialPeriod? {
        guard let quarter = profile.quarterly.first else { return profile.annual.first }
        guard let year = profile.annual.first, year.end > quarter.end else { return quarter }
        return year
    }

    /// Foreign filers may count shares differently from what trades in the US, so per-share maths is skipped.
    static func perShareComparable(_ profile: CompanyProfile, quoteCurrency: String) -> Bool {
        let isForeign = profile.filings.contains { $0.form == "20-F" || $0.form == "6-K" }
        return !isForeign && profile.currency == "USD" && quoteCurrency == "USD"
    }

    static func marketCap(_ profile: CompanyProfile, price: Double, now: Date = .now) -> Double? {
        let periods = (profile.quarterly + profile.annual).sorted { $0.end > $1.end }
        guard let period = periods.first(where: { $0.sharesOutstanding != nil }),
              now.timeIntervalSince(period.end) <= 200 * day,
              let shares = period.sharesOutstanding, shares > 0 else { return nil }
        return shares * price
    }

    static func priceToEarnings(_ profile: CompanyProfile, price: Double, now: Date = .now) -> Double? {
        guard let trailing = trailingEPS(annual: profile.annual, quarterly: profile.quarterly), trailing.value > 0 else { return nil }
        let limit: Double = profile.quarterly.isEmpty ? 460 : 200
        guard now.timeIntervalSince(trailing.end) <= limit * day else { return nil }
        return price / trailing.value
    }
}

private struct KeyFigure: Identifiable {
    let name: String
    let value: String
    var id: String { name }
}

private let notCoveredText = "No company figures for this symbol. Company figures cover US-listed companies."

/// One symbol: price, chart, reported figures, filings and related headlines.
struct CompanyView: View {
    private let symbol: String

    @Environment(FeedStore.self) private var feed
    @Environment(DeskStore.self) private var desk
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var range: ChartRange = Edition.isStore ? .month : .day
    @State private var chartError: String? = nil

    init(symbol: String) {
        self.symbol = symbol
    }

    /// Indexes, currencies, futures and coins never file with the SEC.
    private var canFile: Bool {
        !(symbol.hasPrefix("^") || symbol.contains("=") || symbol.hasSuffix("-USD"))
    }

    private var profile: CompanyProfile? { desk.companies[symbol] }

    private var dayQuote: Quote? {
        let held = [feed.chart(symbol: symbol, range: .day), feed.quotes[symbol]].compactMap { $0 }
        return held.max { $0.asOf < $1.asOf }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                page
            }
            .background(Theme.background)
            .navigationTitle(symbol)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .task(id: symbol) { await load() }
            .task(id: "\(symbol)|\(range.rawValue)") { await loadRange() }
        }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            chartSection
            companySections
            newsSection
            Text("Figures from company filings with the SEC. Prices may be delayed. Not investment advice.")
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
        }
        .padding(Theme.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Done") { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
            watchlistMenu
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                shell.sheet = .alerts
            } label: {
                Label("Add alert", systemImage: "bell.badge")
            }
        }
    }

    private var watchlistMenu: some View {
        Menu {
            ForEach(boards.boards) { board in
                Button {
                    addToWatchlist(board)
                } label: {
                    Label(board.name, systemImage: isWatched(board) ? "checkmark" : board.symbol)
                }
                .disabled(isWatched(board))
            }
        } label: {
            Label("Add to watchlist", systemImage: "text.badge.plus")
        }
    }

    private func isWatched(_ board: Board) -> Bool {
        board.modules.contains { $0.kind == .watchlist && $0.config.symbols.contains(symbol) }
    }

    private func addToWatchlist(_ board: Board) {
        guard var updated = boards.board(board.id), !isWatched(updated) else { return }
        if let index = updated.modules.firstIndex(where: { $0.kind == .watchlist }) {
            updated.modules[index].config.symbols.append(symbol)
        } else {
            var module = Module(title: "Watchlist", kind: .watchlist)
            module.config.symbols = [symbol]
            updated.modules.append(module)
        }
        boards.update(updated)
        Task { await feed.loadPrices([symbol]) }
    }

    // MARK: Price

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let name = profile?.name ?? dayQuote?.name {
                Text(name).font(.mtsTitle).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            if let detail = listing {
                Text(detail).font(.mtsCaption).foregroundStyle(Theme.muted)
            }
            if let quote = dayQuote {
                priceLine(quote)
            }
        }
    }

    private var listing: String? {
        guard let profile else { return nil }
        let parts = [profile.exchange, profile.industry].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private func priceLine(_ quote: Quote) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(Fmt.price(quote.price)) \(quote.currency)")
                .font(.mtsFigureLarge)
                .foregroundStyle(Theme.ink)
            Text("\(Fmt.signed(quote.change))  \(Fmt.percent(quote.changePercent)) today")
                .font(.mtsData)
                .foregroundStyle(Theme.change(quote.change))
        }
        .accessibilityElement(children: .combine)
    }

    private var chartSection: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            ViewThatFits(in: .horizontal) {
                rangeButtons
                ScrollView(.horizontal) { rangeButtons }
            }
            if let quote = feed.chart(symbol: symbol, range: range), quote.points.count > 1 {
                CompanyPriceChart(quote: quote)
                    .frame(height: 220)
                Text("\(range.rawValue) change \(Fmt.percent(quote.changePercent))")
                    .font(.mtsData)
                    .foregroundStyle(Theme.change(quote.change))
                if let chartError {
                    Text("Stale. \(chartError)").font(.mtsCaption).foregroundStyle(Theme.muted)
                }
            } else {
                Text(chartError ?? (feed.chart(symbol: symbol, range: range) == nil ? "Loading" : "No price history"))
                    .font(.mtsBody)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
            }
        }
    }

    private var rangeButtons: some View {
        HStack(spacing: Theme.gap) {
            ForEach(ChartRange.offered) { (option: ChartRange) in
                Button(option.rawValue) { range = option }
                    .buttonStyle(SquareButtonStyle(isOn: option == range))
                    .accessibilityAddTraits(option == range ? .isSelected : [])
            }
        }
    }

    // MARK: Company

    @ViewBuilder private var companySections: some View {
        if !canFile {
            note(notCoveredText)
        } else if let profile {
            if let error = desk.companyErrors[symbol] {
                note("Stale. \(error)")
            }
            keyFigures(profile)
            if profile.annual.isEmpty && profile.quarterly.isEmpty {
                note("No financial statements on file for this symbol.")
            } else if !ProStore.shared.isPro {
                CompanyBars(profile: profile)
                ProMessage("Full income statements, balance sheets and cash flow are part of Awareness Pro.", feature: .research)
            } else {
                CompanyStatements(profile: profile)
                CompanyBars(profile: profile)
            }
            CompanyFilings(filings: profile.filings)
        } else if desk.companyErrors[symbol] != nil && !ContactIdentity.isSet {
            VStack(alignment: .leading, spacing: Theme.gap) {
                note("The SEC only answers apps that give a contact email. Add one to see figures and filings. It stays on this phone and goes only to the SEC and the Bureau of Labor Statistics.")
                Button("Add email in Settings") { shell.sheet = .settings }
                    .buttonStyle(SquareButtonStyle())
            }
        } else if let error = desk.companyErrors[symbol] {
            failure(error)
        } else {
            note("Loading company figures")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.mtsBody).foregroundStyle(Theme.muted)
    }

    @ViewBuilder private func failure(_ error: String) -> some View {
        if error == ServiceError.noData.errorDescription {
            note(notCoveredText)
        } else {
            VStack(alignment: .leading, spacing: Theme.gap) {
                note(error)
                Button("Try again") {
                    Task { await desk.loadCompany(symbol, force: true) }
                }
                .buttonStyle(SquareButtonStyle())
            }
        }
    }

    private func figures(_ profile: CompanyProfile) -> [KeyFigure] {
        var result: [KeyFigure] = []
        if let quote = dayQuote, CompanyFigures.perShareComparable(profile, quoteCurrency: quote.currency) {
            if let cap = CompanyFigures.marketCap(profile, price: quote.price) {
                result.append(KeyFigure(name: "Market value of shares", value: CompactMoney.text(cap)))
            }
            if let ratio = CompanyFigures.priceToEarnings(profile, price: quote.price) {
                result.append(KeyFigure(name: "Price to earnings, last four quarters", value: String(format: "%.1f", ratio)))
            }
        }
        if let year = profile.annual.first, let revenue = year.revenue, revenue > 0 {
            let margins: [(String, Double?)] = [("Gross margin", year.grossProfit),
                                                ("Operating margin", year.operatingIncome),
                                                ("Net margin", year.netIncome)]
            for (name, amount) in margins {
                if let amount {
                    result.append(KeyFigure(name: "\(name), \(year.label)", value: String(format: "%.1f%%", amount / revenue * 100)))
                }
            }
        }
        if let period = CompanyFigures.latestPeriod(profile), let debt = period.debt,
           let equity = period.equity, equity > 0 {
            result.append(KeyFigure(name: "Debt to equity, \(period.label)", value: String(format: "%.2f", debt / equity)))
        }
        return result
    }

    @ViewBuilder private func keyFigures(_ profile: CompanyProfile) -> some View {
        let items = figures(profile)
        if !items.isEmpty {
            let count = typeSize.isAccessibilitySize ? 1 : (sizeClass == .regular ? 4 : 2)
            let columns = Array(repeating: GridItem(.flexible(), spacing: Theme.gap, alignment: .topLeading), count: count)
            VStack(alignment: .leading, spacing: Theme.gap) {
                CompanySectionTitle(text: "Key figures")
                LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.gap) {
                    ForEach(items) { item in
                        figureCell(item)
                    }
                }
            }
        }
    }

    private func figureCell(_ item: KeyFigure) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.name).font(.mtsCaption).foregroundStyle(Theme.muted)
            Text(item.value).font(.mtsFigure).foregroundStyle(Theme.ink)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface)
        .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    // MARK: News

    private var headlines: [SignalItem] {
        let name = dayQuote?.name ?? profile?.name ?? ""
        var seen = Set<String>()
        var result: [SignalItem] = []
        for board in boards.boards {
            for item in feed.state(board.id).items
            where RulesAnalyzer.mentions(item.title, symbol: symbol, name: name) && seen.insert(item.id).inserted {
                result.append(item)
            }
        }
        return Array(result.sorted { $0.publishedAt > $1.publishedAt }.prefix(10))
    }

    private var newsSection: some View {
        let items = headlines
        return VStack(alignment: .leading, spacing: 0) {
            CompanySectionTitle(text: "In the news")
            if items.isEmpty {
                note("No headlines on your boards mention this yet. Add a news module that covers it.")
                    .padding(.top, Theme.gap)
            } else {
                ForEach(items) { item in
                    TileHeadlineRow(item: item)
                    Hairline()
                }
            }
        }
    }

    // MARK: Loading

    private func load() async {
        await loadPrice(.day)
        if canFile { await desk.loadCompany(symbol) }
    }

    private func loadRange() async {
        chartError = nil
        // The day chart is loaded with the page.
        if range != .day { await loadPrice(range) }
    }

    private func loadPrice(_ wanted: ChartRange) async {
        do {
            try await feed.loadChart(symbol: symbol, range: wanted)
        } catch is CancellationError {
            return
        } catch {
            if wanted == range {
                chartError = (error as? ServiceError)?.errorDescription ?? "Could not load the chart."
            }
        }
    }
}

struct CompanySectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.mtsHeadline)
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct CompanyPriceChart: View {
    let quote: Quote
    @Environment(\.dynamicTypeSize) private var typeSize

    private var domain: ClosedRange<Double> {
        let values = quote.points.map(\.value)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = high > low ? (high - low) * 0.06 : max(abs(high) * 0.01, 0.01)
        return (low - pad)...(high + pad)
    }

    var body: some View {
        Chart {
            ForEach(quote.points) { point in
                LineMark(x: .value("Time", point.date), y: .value("Price", point.value))
                    .foregroundStyle(Theme.ink)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
        }
        .chartYScale(domain: domain)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel().font(.mtsData).foregroundStyle(Theme.muted)
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: typeSize.isAccessibilitySize ? 1 : 4)) { _ in
                AxisValueLabel().font(.mtsData).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityLabel("\(quote.name) price chart")
    }
}
