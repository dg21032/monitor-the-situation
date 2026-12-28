import SwiftUI

/// Totals over the positions priced in the most common currency. Currencies are never mixed.
struct TilePortfolioSummary {
    var currency = "USD"
    var included = 0
    var missingQuote = 0
    var otherCurrency = 0
    var value = 0.0
    var cost = 0.0
    var dayChange = 0.0

    var totalReturn: Double { value - cost }
    var totalPercent: Double { cost == 0 ? 0 : totalReturn / cost * 100 }
    var dayPercent: Double {
        let before = value - dayChange
        return before == 0 ? 0 : dayChange / before * 100
    }

    var exclusionNote: String? {
        var parts: [String] = []
        if missingQuote > 0 { parts.append("\(missingQuote) excluded, no quote") }
        if otherCurrency > 0 { parts.append("\(otherCurrency) excluded, not \(currency)") }
        return parts.isEmpty ? nil : parts.joined(separator: ". ")
    }

    /// London prices arrive in pence.
    static func normalized(_ quote: Quote) -> (currency: String, scale: Double) {
        quote.currency == "GBp" ? ("GBP", 0.01) : (quote.currency, 1)
    }

    init(positions: [Position], quotes: [String: Quote]) {
        var priced: [(Position, Quote)] = []
        for position in positions {
            if let quote = quotes[position.symbol] {
                priced.append((position, quote))
            } else {
                missingQuote += 1
            }
        }
        var counts: [String: Int] = [:]
        for pair in priced { counts[Self.normalized(pair.1).currency, default: 0] += 1 }
        let ranked = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        if let first = ranked.first { currency = first.key }
        for (position, quote) in priced {
            let unit = Self.normalized(quote)
            guard unit.currency == currency else {
                otherCurrency += 1
                continue
            }
            included += 1
            value += position.quantity * quote.price * unit.scale
            cost += position.quantity * position.costBasis * unit.scale
            dayChange += position.quantity * quote.change * unit.scale
        }
    }

    func moneyChange(_ amount: Double) -> String {
        (amount >= 0 ? "+" : "−") + Fmt.money(abs(amount), currency)
    }
}

struct PortfolioTile: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed
    @Environment(LibraryStore.self) private var library

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let summary = TilePortfolioSummary(positions: library.positions, quotes: feed.quotes)
        if library.positions.isEmpty {
            TileMessage(text: "Open this tile to add your holdings.")
        } else if summary.included == 0 {
            TileMessage(text: TileText.empty(isLoading: feed.refreshing.contains(board.id),
                                             error: feed.moduleErrors[module.id],
                                             fallback: TileText.waiting))
        } else {
            ViewThatFits(in: .vertical) {
                PortfolioFigures(summary: summary, showsReturn: module.span != .small)
                PortfolioFigures(summary: summary, showsReturn: false)
            }
        }
    }
}

private struct PortfolioFigures: View {
    let summary: TilePortfolioSummary
    let showsReturn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Fmt.money(summary.value, summary.currency))
                .font(.mtsFigureLarge)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            line("Today", summary.dayChange, summary.dayPercent)
            if showsReturn { line("Total return", summary.totalReturn, summary.totalPercent) }
            if let note = summary.exclusionNote {
                Text(note).font(.mtsCaption).foregroundStyle(Theme.muted)
            }
        }
        .padding(10)
        .accessibilityElement(children: .combine)
    }

    private func line(_ title: String, _ amount: Double, _ percent: Double) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.mtsCaption).foregroundStyle(Theme.muted)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text(summary.moneyChange(amount))
                    Text(Fmt.percent(percent))
                }
                .fixedSize()
                VStack(alignment: .leading, spacing: 1) {
                    Text(summary.moneyChange(amount))
                    Text(Fmt.percent(percent))
                }
            }
            .font(.mtsData)
            .foregroundStyle(Theme.change(amount))
        }
    }
}

struct PortfolioDetail: View {
    @Environment(FeedStore.self) private var feed
    @Environment(LibraryStore.self) private var library

    @State private var editingID: UUID? = nil
    @State private var symbol = ""
    @State private var quantity = ""
    @State private var cost = ""

    var body: some View {
        let summary = TilePortfolioSummary(positions: library.positions, quotes: feed.quotes)
        VStack(alignment: .leading, spacing: 0) {
            if summary.included > 0 {
                PortfolioFigures(summary: summary, showsReturn: true)
                Hairline()
            }
            if library.positions.isEmpty {
                TileMessage(text: "No holdings yet. Add one below.")
            }
            ForEach(library.positions) { position in
                holdingRow(position)
                Hairline()
            }
            form
            if summary.included > 0 {
                Hairline()
                PortfolioBreakdown(summary: summary)
            }
            Text("Prices may be delayed. Not investment advice.")
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
                .padding(Theme.gutter)
        }
    }

    private func holdingRow(_ position: Position) -> some View {
        Button {
            startEditing(position)
        } label: {
            PositionRow(position: position, quote: feed.quotes[position.symbol])
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edits this holding")
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(editingID == nil ? "Add holding" : "Edit holding")
                .font(.mtsHeadline)
                .foregroundStyle(Theme.ink)
            field("Symbol", text: $symbol, keyboard: .asciiCapable)
            field("Quantity", text: $quantity, keyboard: .decimalPad)
            field("Cost per share", text: $cost, keyboard: .decimalPad)
            HStack(spacing: Theme.gap) {
                Button("Save") { save() }
                    .buttonStyle(SquareButtonStyle())
                    .disabled(draft == nil)
                if editingID != nil {
                    Button("Cancel") { reset() }.buttonStyle(SquareButtonStyle())
                    Button("Delete") { deleteEditing() }.buttonStyle(SquareButtonStyle())
                }
            }
        }
        .padding(Theme.gutter)
    }

    private func field(_ title: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.mtsCaption).foregroundStyle(Theme.muted)
            TextField(title, text: text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(.mtsFigure)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(Theme.surface)
                .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
        }
    }

    private static func number(_ text: String) -> Double? {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.number(from: text)?.doubleValue ?? Double(text)
    }

    private static func string(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...8)))
    }

    private var draft: Position? {
        let name = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !name.isEmpty,
              let amount = Self.number(quantity), amount > 0,
              let basis = Self.number(cost), basis >= 0 else { return nil }
        return Position(id: editingID ?? UUID(), symbol: name, quantity: amount, costBasis: basis)
    }

    private func startEditing(_ position: Position) {
        editingID = position.id
        symbol = position.symbol
        quantity = Self.string(position.quantity)
        cost = Self.string(position.costBasis)
    }

    private func save() {
        guard let position = draft else { return }
        if let index = library.positions.firstIndex(where: { $0.id == position.id }) {
            library.positions[index] = position
        } else {
            library.positions.append(position)
        }
        reset()
        Task { await feed.loadPrices([position.symbol]) }
    }

    private func deleteEditing() {
        library.positions.removeAll { $0.id == editingID }
        reset()
    }

    private func reset() {
        editingID = nil
        symbol = ""
        quantity = ""
        cost = ""
    }
}

private struct PositionRow: View {
    let position: Position
    let quote: Quote?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(position: Position, quote: Quote?) {
        self.position = position
        self.quote = quote
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 1) {
                Text(position.symbol).font(.mtsFigure).foregroundStyle(Theme.ink)
                Text("\(position.quantity.formatted()) at \(Fmt.price(position.costBasis))")
                    .font(.mtsData)
                    .foregroundStyle(Theme.muted)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
            worth
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var worth: some View {
        if let quote {
            let unit = TilePortfolioSummary.normalized(quote)
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 1) {
                Text(Fmt.money(position.quantity * quote.price * unit.scale, unit.currency))
                    .font(.mtsFigure)
                    .foregroundStyle(Theme.ink)
                Text(Fmt.percent(quote.changePercent))
                    .font(.mtsData)
                    .foregroundStyle(Theme.change(quote.change))
            }
            .lineLimit(1)
        } else {
            Text("No quote").font(.mtsCaption).foregroundStyle(Theme.muted)
        }
    }
}

private struct PortfolioBreakdown: View {
    let summary: TilePortfolioSummary
    @Environment(FeedStore.self) private var feed
    @Environment(LibraryStore.self) private var library
    @Environment(DeskStore.self) private var desk
    @State private var isLoadingHistory = true

    private static let benchmarkSymbol = "^GSPC"

    init(summary: TilePortfolioSummary) {
        self.summary = summary
    }

    private var holdings: [PortfolioMath.Holding] {
        PortfolioMath.holdings(positions: library.positions, quotes: feed.quotes, currency: summary.currency)
    }

    var body: some View {
        let held = holdings
        let symbols = held.map(\.symbol).sorted()
        VStack(alignment: .leading, spacing: 16) {
            drivers(held)
            weights(held)
            yearReturn(held)
            industries(held)
        }
        .padding(Theme.gutter)
        .task(id: symbols) { await loadHistory(symbols) }
        .task(id: symbols) { await loadProfiles(symbols) }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.mtsHeadline)
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.mtsCaption).foregroundStyle(Theme.muted)
    }

    private func drivers(_ held: [PortfolioMath.Holding]) -> some View {
        let ordered = PortfolioMath.drivers(held)
        let largest = ordered.map { abs($0.dayChange) }.max() ?? 0
        return VStack(alignment: .leading, spacing: 6) {
            heading("What drove the day")
            ForEach(ordered) { holding in
                BarRow(name: holding.symbol, figure: summary.moneyChange(holding.dayChange),
                       fraction: largest > 0 ? abs(holding.dayChange) / largest : 0,
                       color: Theme.change(holding.dayChange))
            }
        }
    }

    private func weights(_ held: [PortfolioMath.Holding]) -> some View {
        let shares = PortfolioMath.weights(held)
        return VStack(alignment: .leading, spacing: 6) {
            heading("Weight of each holding")
            if let first = shares.first {
                note("\(first.name) is the largest holding, at \(share(first.weight)) of the total.")
            }
            ForEach(shares) { item in
                BarRow(name: item.name, figure: share(item.weight), fraction: item.weight, color: Theme.ink)
            }
        }
    }

    private func yearReturn(_ held: [PortfolioMath.Holding]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            heading("Past year against the S&P 500")
            note("If you had held today's positions. Purchase dates are not known, so this is not your actual return. Price change only.")
            if let result = comparison(held) {
                returnLine("These holdings", result.portfolio)
                returnLine("S&P 500", result.benchmark)
                note("From \(result.start.formatted(date: .abbreviated, time: .omitted)).")
                if result.included.count < held.count {
                    note("\(held.count - result.included.count) left out, no price history.")
                }
                if summary.currency != "USD" {
                    note("Holdings are in \(summary.currency) and the S&P 500 is in US dollars. Exchange rates are not applied.")
                }
            } else {
                note(isLoadingHistory ? "Loading" : "No price history to compare.")
            }
        }
    }

    private func comparison(_ held: [PortfolioMath.Holding]) -> PortfolioMath.Comparison? {
        var history: [String: [PricePoint]] = [:]
        for holding in held {
            history[holding.symbol] = feed.chart(symbol: holding.symbol, range: .year)?.points
        }
        let benchmark = feed.chart(symbol: Self.benchmarkSymbol, range: .year)?.points ?? []
        return PortfolioMath.comparison(held, history: history, benchmark: benchmark)
    }

    private func returnLine(_ title: String, _ percent: Double) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title).font(.mtsBody).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                Text(Fmt.percent(percent)).font(.mtsFigure).foregroundStyle(Theme.change(percent))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.mtsBody).foregroundStyle(Theme.ink)
                Text(Fmt.percent(percent)).font(.mtsFigure).foregroundStyle(Theme.change(percent))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func industries(_ held: [PortfolioMath.Holding]) -> some View {
        var names: [String: String] = [:]
        for holding in held { names[holding.symbol] = desk.companies[holding.symbol]?.industry }
        let mix = PortfolioMath.industryMix(held, industries: names)
        let isLoading = held.contains { desk.isLoading($0.symbol) }
        return VStack(alignment: .leading, spacing: 6) {
            heading("Industry mix")
            if isLoading { note("Loading industries") }
            ForEach(mix) { item in
                BarRow(name: item.name, figure: share(item.weight), fraction: item.weight, color: Theme.ink)
            }
        }
    }

    private func share(_ weight: Double) -> String {
        weight.formatted(.percent.precision(.fractionLength(1)))
    }

    private func loadHistory(_ symbols: [String]) async {
        isLoadingHistory = true
        for symbol in symbols + [Self.benchmarkSymbol] {
            if Task.isCancelled { return }
            // A symbol that fails is reported as left out.
            try? await feed.loadChart(symbol: symbol, range: .year)
        }
        isLoadingHistory = false
    }

    private func loadProfiles(_ symbols: [String]) async {
        for symbol in symbols {
            if Task.isCancelled { return }
            await desk.loadCompany(symbol)
        }
    }
}

/// A named figure with a thin bar under it showing its size.
private struct BarRow: View {
    let name: String
    let figure: String
    /// 0...1
    let fraction: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    title
                    Spacer(minLength: 8)
                    amount
                }
                VStack(alignment: .leading, spacing: 1) {
                    title
                    amount
                }
            }
            GeometryReader { proxy in
                Rectangle()
                    .fill(color)
                    .frame(width: proxy.size.width * CGFloat(min(max(fraction, 0), 1)))
            }
            .frame(height: 3)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(name).font(.mtsBody).foregroundStyle(Theme.ink)
    }

    private var amount: some View {
        Text(figure).font(.mtsData).foregroundStyle(Theme.ink)
    }
}
