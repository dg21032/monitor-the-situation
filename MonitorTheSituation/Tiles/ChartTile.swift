import SwiftUI
import Charts

struct ChartTile: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed
    @State private var loadError: String? = nil

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    private var symbol: String? { module.config.symbols.first }

    var body: some View {
        Group {
            if let symbol {
                loaded(symbol)
            } else {
                TileMessage(text: "Add a symbol in the module settings.")
            }
        }
        .task(id: "\(symbol ?? "")|\(module.config.range.rawValue)") { await load() }
    }

    @ViewBuilder private func loaded(_ symbol: String) -> some View {
        if let quote = feed.chart(symbol: symbol, range: module.config.range) {
            VStack(alignment: .leading, spacing: 4) {
                TileQuoteHeader(quote: quote)
                TileLineChart(quote: quote, showsAxis: module.span != .small)
                    .allowsHitTesting(false)
            }
            .padding(10)
        } else {
            TileMessage(text: TileText.empty(isLoading: feed.refreshing.contains(board.id),
                                             error: feed.moduleErrors[module.id] ?? loadError,
                                             fallback: "Loading"))
        }
    }

    private func load() async {
        guard let symbol, feed.chart(symbol: symbol, range: module.config.range) == nil else { return }
        do {
            try await feed.loadChart(symbol: symbol, range: module.config.range)
            loadError = nil
        } catch is CancellationError {
            return
        } catch {
            loadError = (error as? ServiceError)?.errorDescription ?? "Could not load the chart."
        }
    }
}

struct ChartDetail: View {
    private let module: Module
    @Environment(FeedStore.self) private var feed
    @State private var range: ChartRange
    @State private var selectedDate: Date? = nil
    @State private var loadError: String? = nil

    init(module: Module) {
        self.module = module
        _range = State(initialValue: module.config.range)
    }

    private var symbol: String? { module.config.symbols.first }

    var body: some View {
        Group {
            if let symbol {
                VStack(alignment: .leading, spacing: Theme.gap) {
                    Text(symbol).font(.mtsFigure).foregroundStyle(Theme.muted)
                    rangePicker
                    chartArea(symbol)
                }
                .padding(Theme.gutter)
            } else {
                TileMessage(text: "Add a symbol in the module settings.")
            }
        }
        .task(id: "\(symbol ?? "")|\(range.rawValue)") { await load() }
    }

    private var rangePicker: some View {
        HStack(spacing: Theme.gap) {
            ForEach(ChartRange.allCases) { option in
                Button(option.rawValue) {
                    selectedDate = nil
                    range = option
                }
                .buttonStyle(SquareButtonStyle(isOn: option == range))
                .accessibilityAddTraits(option == range ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private func chartArea(_ symbol: String) -> some View {
        if let quote = feed.chart(symbol: symbol, range: range) {
            TileQuoteHeader(quote: quote)
            readout(quote)
            TileLineChart(quote: quote, showsAxis: true, showsDates: true, selected: nearest(quote))
                .chartXSelection(value: $selectedDate)
                .frame(height: 280)
            Text("Dashed line: \(range == .day ? "previous close" : "close before this period"), \(Fmt.price(quote.previousClose))")
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
            if let loadError {
                Text("Stale. \(loadError)").font(.mtsCaption).foregroundStyle(Theme.muted)
            }
        } else {
            TileMessage(text: loadError ?? "Loading")
        }
    }

    private func readout(_ quote: Quote) -> some View {
        Group {
            if let point = nearest(quote) {
                Text("\(point.date.formatted(date: .abbreviated, time: .shortened))  \(Fmt.price(point.value))")
            } else {
                Text("Drag on the chart to inspect")
            }
        }
        .font(.mtsData)
        .foregroundStyle(Theme.muted)
    }

    private func nearest(_ quote: Quote) -> PricePoint? {
        guard let selectedDate else { return nil }
        return quote.points.min {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        }
    }

    private func load() async {
        guard let symbol else { return }
        loadError = nil
        do {
            try await feed.loadChart(symbol: symbol, range: range)
        } catch is CancellationError {
            return
        } catch {
            loadError = (error as? ServiceError)?.errorDescription ?? "Could not load the chart."
        }
    }
}

private struct TileQuoteHeader: View {
    let quote: Quote

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                price
                change
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: 1) {
                price
                change
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(quote.name), \(Fmt.price(quote.price)), \(Fmt.percent(quote.changePercent))")
    }

    private var price: some View {
        Text(Fmt.price(quote.price)).font(.mtsFigureLarge).foregroundStyle(Theme.ink)
    }

    private var change: some View {
        Text("\(Fmt.signed(quote.change))  \(Fmt.percent(quote.changePercent))")
            .font(.mtsData)
            .foregroundStyle(Theme.change(quote.change))
    }
}

private struct TileLineChart: View {
    let quote: Quote
    var showsAxis = false
    var showsDates = false
    var selected: PricePoint? = nil

    private var domain: ClosedRange<Double> {
        let values = quote.points.map(\.value) + (quote.previousClose > 0 ? [quote.previousClose] : [])
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = high > low ? (high - low) * 0.06 : max(abs(high) * 0.01, 0.01)
        return (low - pad)...(high + pad)
    }

    var body: some View {
        if quote.points.count < 2 {
            Text("No price history").font(.mtsCaption).foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            chart
        }
    }

    private var chart: some View {
        Chart {
            ForEach(quote.points) { point in
                LineMark(x: .value("Time", point.date), y: .value("Price", point.value))
                    .foregroundStyle(Theme.ink)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            if quote.previousClose > 0 {
                RuleMark(y: .value("Previous close", quote.previousClose))
                    .foregroundStyle(Theme.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            if let selected {
                RuleMark(x: .value("Selected", selected.date))
                    .foregroundStyle(Theme.accentMark)
                PointMark(x: .value("Time", selected.date), y: .value("Price", selected.value))
                    .symbol(.square)
                    .foregroundStyle(Theme.accentMark)
            }
        }
        .chartYScale(domain: domain)
        .chartYAxis {
            if showsAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel().font(.mtsData).foregroundStyle(Theme.muted)
                }
            }
        }
        .chartXAxis {
            if showsDates {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel().font(.mtsData).foregroundStyle(Theme.muted)
                }
            }
        }
        .accessibilityLabel("\(quote.name) price chart")
    }
}
