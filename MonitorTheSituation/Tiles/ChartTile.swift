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
    @State private var loadError: String? = nil
    @AppStorage("chart.candles") private var wantsCandles = false
    @AppStorage("chart.average50") private var wantsAverage50 = false
    @AppStorage("chart.average200") private var wantsAverage200 = false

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
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.gap) {
                ForEach(ChartRange.offered) { option in
                    Button(option.rawValue) { range = option }
                        .buttonStyle(SquareButtonStyle(isOn: option == range))
                        .accessibilityAddTraits(option == range ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder private func chartArea(_ symbol: String) -> some View {
        if let quote = feed.chart(symbol: symbol, range: range) {
            TileQuoteHeader(quote: quote)
            DetailPlot(quote: quote, range: range, wantsCandles: $wantsCandles,
                       wantsAverage50: $wantsAverage50, wantsAverage200: $wantsAverage200)
                .id("\(symbol)|\(range.rawValue)")
            Text("Dashed line: \(range == .day ? "previous close" : "close before this period"), \(Fmt.price(quote.previousClose))")
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
            Text("Prices may be delayed. Not investment advice.")
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
            if let loadError {
                Text("Stale. \(loadError)").font(.mtsCaption).foregroundStyle(Theme.muted)
            }
        } else {
            TileMessage(text: loadError ?? "Loading")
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

/// The price chart of the detail view. The x axis counts trading periods, so nights and weekends leave no gap.
private struct DetailPlot: View {
    let quote: Quote
    let range: ChartRange
    @Binding var wantsCandles: Bool
    @Binding var wantsAverage50: Bool
    @Binding var wantsAverage200: Bool

    @State private var width: CGFloat = 320
    @State private var selectedX: Double? = nil
    @ScaledMetric(relativeTo: .caption) private var axisWidth: CGFloat = 56
    @Environment(\.dynamicTypeSize) private var typeSize

    /// A 4 pt body and a 2 pt gap.
    private static let candleSlot = 6.0
    /// Beyond this many bars to a candle, candles say little and are not offered.
    private static let densest = 8

    init(quote: Quote, range: ChartRange, wantsCandles: Binding<Bool>,
         wantsAverage50: Binding<Bool>, wantsAverage200: Binding<Bool>) {
        self.quote = quote
        self.range = range
        _wantsCandles = wantsCandles
        _wantsAverage50 = wantsAverage50
        _wantsAverage200 = wantsAverage200
    }

    private var bars: [PriceBar] { quote.bars ?? [] }
    private var plotWidth: Double { max(60, Double(width - axisWidth) - 8) }
    private var group: Int { ChartMath.groupSize(count: bars.count, width: plotWidth, slot: Self.candleSlot) }
    private var canShowCandles: Bool { bars.count > 1 && group <= Self.densest }
    private var showsCandles: Bool { wantsCandles && canShowCandles }
    private var canAverage50: Bool { ChartMath.canAverage(quote.points, period: 50) }
    private var canAverage200: Bool { ChartMath.canAverage(quote.points, period: 200) }

    /// Candles, or one flat slot for each point of the line.
    private var slots: [ChartSlot] {
        if showsCandles { return ChartMath.aggregate(bars, size: group) }
        let volumes = Dictionary(bars.map { ($0.date, $0.volume) }, uniquingKeysWith: { first, _ in first })
        return quote.points.map { point -> ChartSlot in
            let bar = PriceBar(date: point.date, open: point.value, high: point.value, low: point.value,
                               close: point.value, volume: volumes[point.date] ?? 0)
            return ChartSlot(bar: bar, end: point.date)
        }
    }

    private var averages: [AverageLine] {
        var result: [AverageLine] = []
        if wantsAverage50 && canAverage50 {
            result.append(AverageLine(period: 50, points: ChartMath.movingAverage(quote.points, period: 50)))
        }
        if wantsAverage200 && canAverage200 {
            result.append(AverageLine(period: 200, points: ChartMath.movingAverage(quote.points, period: 200)))
        }
        return result
    }

    var body: some View {
        let shown = slots
        VStack(alignment: .leading, spacing: Theme.gap) {
            options
            if shown.count < 2 {
                Text("No price history").font(.mtsCaption).foregroundStyle(Theme.muted)
            } else {
                readout(shown)
                priceChart(shown, lines: averages)
                    .frame(height: 280)
                if shown.contains(where: { $0.bar.volume > 0 }) {
                    volumeChart(shown)
                }
                extremes
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width = newWidth
            selectedX = nil
        }
    }

    private var options: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.gap) {
                option("Line", isOn: !showsCandles) {
                    wantsCandles = false
                    selectedX = nil
                }
                if canShowCandles {
                    option("Candles", isOn: showsCandles) {
                        wantsCandles = true
                        selectedX = nil
                    }
                }
                if canAverage50 {
                    option("50-day average", isOn: wantsAverage50) { wantsAverage50.toggle() }
                }
                if canAverage200 {
                    option("200-day average", isOn: wantsAverage200) { wantsAverage200.toggle() }
                }
            }
        }
    }

    private func option(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(SquareButtonStyle(isOn: isOn))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func selectedIndex(_ count: Int) -> Int? {
        guard let selectedX, count > 0 else { return nil }
        return min(max(Int(selectedX.rounded()), 0), count - 1)
    }

    private func dateText(_ date: Date) -> String {
        switch range {
        case .day, .week: date.formatted(date: .abbreviated, time: .shortened)
        case .month, .year, .fiveYears: date.formatted(date: .abbreviated, time: .omitted)
        }
    }

    private func readout(_ shown: [ChartSlot]) -> some View {
        Text(readoutText(shown))
            .font(.mtsData)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func readoutText(_ shown: [ChartSlot]) -> String {
        guard let index = selectedIndex(shown.count) else { return "Drag on the chart to inspect" }
        let slot = shown[index]
        let bar = slot.bar
        guard showsCandles else { return "\(dateText(bar.date))  \(Fmt.price(bar.close))" }
        let date = slot.end == bar.date ? dateText(bar.date) : "\(dateText(bar.date)) to \(dateText(slot.end))"
        return "\(date)\nOpen \(Fmt.price(bar.open))  High \(Fmt.price(bar.high))\nLow \(Fmt.price(bar.low))  Close \(Fmt.price(bar.close))"
    }

    @ViewBuilder private var extremes: some View {
        if let extent = ChartMath.highLow(points: quote.points, bars: quote.bars) {
            Text("High \(Fmt.price(extent.high))  Low \(Fmt.price(extent.low))")
                .font(.mtsData)
                .foregroundStyle(Theme.ink)
                .accessibilityLabel("Range high \(Fmt.price(extent.high)), low \(Fmt.price(extent.low))")
        }
    }

    private func yDomain(_ shown: [ChartSlot], lines: [AverageLine]) -> ClosedRange<Double> {
        var values = shown.flatMap { [$0.bar.high, $0.bar.low] }
        for line in lines { values += line.points.map(\.value) }
        if quote.previousClose > 0 { values.append(quote.previousClose) }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = high > low ? (high - low) * 0.06 : max(abs(high) * 0.01, 0.01)
        return (low - pad)...(high + pad)
    }

    private func xDomain(_ count: Int) -> ClosedRange<Double> { -0.5...(Double(count) - 0.5) }

    private func markWidth(_ count: Int) -> CGFloat {
        CGFloat(max(1, min(12, plotWidth / Double(max(1, count)) - 2)))
    }

    private func priceChart(_ shown: [ChartSlot], lines: [AverageLine]) -> some View {
        Chart {
            if showsCandles {
                candleMarks(shown)
            } else {
                lineMarks(shown)
            }
            averageMarks(shown, lines: lines)
            if quote.previousClose > 0 {
                RuleMark(y: .value("Previous close", quote.previousClose))
                    .foregroundStyle(Theme.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            if let index = selectedIndex(shown.count) {
                RuleMark(x: .value("Selected", Double(index)))
                    .foregroundStyle(Theme.accentMark)
            }
        }
        .chartXScale(domain: xDomain(shown.count))
        .chartYScale(domain: yDomain(shown, lines: lines))
        .chartXSelection(value: $selectedX)
        .chartXAxis { dateAxis(shown) }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        axisText(abs(number) < 1_000_000 ? number.formatted(.number.precision(.significantDigits(1...6)))
                                 : number.formatted(.number.notation(.compactName)))
                    }
                }
            }
        }
        .accessibilityLabel(summary(shown))
    }

    private func axisText(_ text: String) -> some View {
        Text(text)
            .font(.mtsData)
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: axisWidth, alignment: .leading)
    }

    private func dateAxis(_ shown: [ChartSlot]) -> some AxisContent {
        let last = Double(shown.count - 1)
        let marks: [Double] = typeSize.isAccessibilitySize
            ? [(last * 0.2).rounded(), (last * 0.8).rounded()]
            : [(last * 0.12).rounded(), (last * 0.5).rounded(), (last * 0.88).rounded()]
        return AxisMarks(values: marks) { value in
            AxisValueLabel(anchor: .top) {
                if let x = value.as(Double.self), shown.indices.contains(Int(x)) {
                    Text(axisDate(shown[Int(x)].bar.date)).font(.mtsData).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func axisDate(_ date: Date) -> String {
        switch range {
        case .day: date.formatted(date: .omitted, time: .shortened)
        case .week, .month: date.formatted(.dateTime.month(.abbreviated).day())
        case .year, .fiveYears: date.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
        }
    }

    @ChartContentBuilder private func lineMarks(_ shown: [ChartSlot]) -> some ChartContent {
        ForEach(Array(shown.enumerated()), id: \.offset) { pair in
            LineMark(x: .value("Time", Double(pair.offset)), y: .value("Price", pair.element.bar.close),
                     series: .value("Series", "Price"))
                .foregroundStyle(Theme.ink)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
        }
    }

    /// Rising candles are hollow and falling ones solid, so direction does not depend on color.
    @ChartContentBuilder private func candleMarks(_ shown: [ChartSlot]) -> some ChartContent {
        let thickness: CGFloat = markWidth(shown.count)
        ForEach(Array(shown.enumerated()), id: \.offset) { pair in
            let x: Double = Double(pair.offset)
            let bar: PriceBar = pair.element.bar
            let color: Color = bar.close >= bar.open ? Theme.up : Theme.down
            let top: Double = max(bar.open, bar.close)
            let bottom: Double = min(bar.open, bar.close)
            RuleMark(x: .value("Time", x), yStart: .value("High", bar.high), yEnd: .value("Top", top))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 1))
            RuleMark(x: .value("Time", x), yStart: .value("Bottom", bottom), yEnd: .value("Low", bar.low))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 1))
            RectangleMark(x: .value("Time", x), yStart: .value("Bottom", bottom), yEnd: .value("Top", top),
                          width: .fixed(thickness))
                .foregroundStyle(color)
            if bar.close >= bar.open && thickness > 2 && top > bottom {
                RectangleMark(x: .value("Time", x), yStart: .value("Bottom", bottom), yEnd: .value("Top", top),
                              width: .fixed(thickness - 2))
                    .foregroundStyle(Theme.background)
            }
        }
    }

    @ChartContentBuilder private func averageMarks(_ shown: [ChartSlot], lines: [AverageLine]) -> some ChartContent {
        ForEach(lines) { line in
            ForEach(Array(shown.enumerated()), id: \.offset) { pair in
                if let value = ChartMath.value(at: pair.element.end, in: line.points) {
                    LineMark(x: .value("Time", Double(pair.offset)), y: .value("Average", value),
                             series: .value("Series", line.label))
                        .foregroundStyle(line.color)
                        .lineStyle(line.stroke)
                }
            }
            if let value = line.points.last?.value {
                PointMark(x: .value("Time", Double(shown.count - 1)), y: .value("Average", value))
                    .symbolSize(0)
                    .annotation(position: .topLeading, spacing: 0) {
                        Text(line.label).font(.mtsData).foregroundStyle(Theme.ink)
                    }
            }
        }
    }

    private func volumeChart(_ shown: [ChartSlot]) -> some View {
        let top = shown.map(\.bar.volume).max() ?? 1
        let thickness = markWidth(shown.count)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Volume").font(.mtsCaption).foregroundStyle(Theme.muted)
            Chart {
                ForEach(Array(shown.enumerated()), id: \.offset) { pair in
                    RectangleMark(x: .value("Time", Double(pair.offset)), yStart: .value("Zero", 0.0),
                                  yEnd: .value("Volume", pair.element.bar.volume), width: .fixed(thickness))
                        .foregroundStyle(pair.offset == selectedIndex(shown.count) ? Theme.accentMark : Theme.muted)
                }
            }
            .chartXScale(domain: xDomain(shown.count))
            .chartYScale(domain: 0...max(top, 1))
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(values: [top]) { _ in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel {
                        axisText(top.formatted(.number.notation(.compactName)))
                    }
                }
            }
            .frame(height: 56)
            .accessibilityLabel("Volume bars. Highest \(top.formatted(.number.notation(.compactName)))")
        }
    }

    private func summary(_ shown: [ChartSlot]) -> String {
        var text = "\(quote.name) \(showsCandles ? "candle" : "line") chart, \(range.rawValue)"
        if let first = shown.first?.bar, let last = shown.last?.bar {
            text += ", from \(Fmt.price(first.close)) to \(Fmt.price(last.close))"
        }
        if let extent = ChartMath.highLow(points: quote.points, bars: quote.bars) {
            text += ", high \(Fmt.price(extent.high)), low \(Fmt.price(extent.low))"
        }
        for line in averages {
            if let value = line.points.last?.value { text += ", \(line.period)-day average \(Fmt.price(value))" }
        }
        return text
    }
}

private struct AverageLine: Identifiable {
    let period: Int
    let points: [PricePoint]
    var id: Int { period }
    var label: String { "\(period)d" }
    var color: Color { Theme.series[(period == 50 ? 1 : 2) % Theme.series.count] }
    var stroke: StrokeStyle { StrokeStyle(lineWidth: 1, dash: period == 50 ? [2, 2] : [9, 3]) }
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
        .accessibilityLabel("\(quote.name), \(Fmt.price(quote.price)), \(WorldMarkets.changeText(quote))")
    }

    private var price: some View {
        Text(Fmt.price(quote.price)).font(.mtsFigureLarge).foregroundStyle(Theme.ink)
    }

    private var change: some View {
        Text(WorldMarkets.isYield(quote.symbol) ? WorldMarkets.changeText(quote) : "\(Fmt.signed(quote.change))  \(Fmt.percent(quote.changePercent))")
            .font(.mtsData)
            .foregroundStyle(Theme.change(quote.change))
    }
}

private struct TileLineChart: View {
    let quote: Quote
    var showsAxis = false

    private var domain: ClosedRange<Double> {
        let values = quote.points.map(\.value) + (quote.previousClose > 0 ? [quote.previousClose] : [])
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = high > low ? (high - low) * 0.06 : max(abs(high) * 0.01, 0.01)
        return (low - pad)...(high + pad)
    }

    private var summary: String {
        var text = "\(quote.name) price chart"
        if let extent = ChartMath.highLow(points: quote.points, bars: nil) {
            text += ", high \(Fmt.price(extent.high)), low \(Fmt.price(extent.low))"
        }
        return text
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
        .chartXAxis(.hidden)
        .accessibilityLabel(summary)
    }
}
