import SwiftUI
import Charts

private let compareLimit = 5

/// One symbol's percent change on the dates shared by all.
private struct CompareLine: Identifiable {
    let symbol: String
    /// Position among the module's symbols, which fixes the line's color and dash.
    let slot: Int
    let points: [PricePoint]
    var id: String { symbol }
    var last: Double { points.last?.value ?? 0 }
}

private enum CompareStyle {
    private static let dashes: [[CGFloat]] = [[], [7, 3], [2, 2], [10, 3, 2, 3], [4, 2, 1, 2, 1, 2]]

    static func color(_ slot: Int) -> Color { Theme.series[slot % Theme.series.count] }
    static func stroke(_ slot: Int) -> StrokeStyle { StrokeStyle(lineWidth: 1.5, dash: dashes[slot % dashes.count]) }
}

@MainActor
private enum CompareData {
    static func lines(symbols: [String], range: ChartRange, feed: FeedStore) -> [CompareLine] {
        let loaded: [(Int, String, [PricePoint])] = symbols.enumerated().compactMap { pair -> (Int, String, [PricePoint])? in
            guard let points = feed.chart(symbol: pair.element, range: range)?.points,
                  points.count > 1, (points.first?.value ?? 0) > 0 else { return nil }
            return (pair.offset, pair.element, points)
        }
        let rebased = ChartMath.rebased(loaded.map { $0.2 })
        return zip(loaded, rebased).compactMap { pair -> CompareLine? in
            pair.1.isEmpty ? nil : CompareLine(symbol: pair.0.1, slot: pair.0.0, points: pair.1)
        }
    }

    /// Fetches the symbols side by side. Returns the message of one failure, if any.
    static func load(_ symbols: [String], range: ChartRange, feed: FeedStore) async -> String? {
        await withTaskGroup(of: String?.self) { group in
            for symbol in symbols {
                group.addTask {
                    do {
                        try await feed.loadChart(symbol: symbol, range: range)
                        return nil
                    } catch is CancellationError {
                        return nil
                    } catch {
                        let reason = (error as? ServiceError)?.errorDescription ?? "Could not load the chart."
                        return "\(symbol): \(reason)"
                    }
                }
            }
            var failure: String? = nil
            for await message in group {
                if let message { failure = message }
            }
            return failure
        }
    }
}

struct CompareTile: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed
    @State private var loadError: String? = nil

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    private var symbols: [String] { Array(module.config.symbols.prefix(compareLimit)) }

    var body: some View {
        content
            .task(id: "\(symbols.joined(separator: ","))|\(module.config.range.rawValue)") { await load() }
    }

    @ViewBuilder private var content: some View {
        let lines = CompareData.lines(symbols: symbols, range: module.config.range, feed: feed)
        if symbols.isEmpty {
            TileMessage(text: "Open this tile to add symbols.")
        } else if (lines.first?.points.count ?? 0) < 2 {
            TileMessage(text: TileText.empty(isLoading: feed.refreshing.contains(board.id),
                                             error: feed.moduleErrors[module.id] ?? loadError,
                                             fallback: "Loading"))
        } else {
            CompareChart(lines: lines, range: module.config.range, isSmall: module.span == .small,
                         selectedX: .constant(nil))
                .allowsHitTesting(false)
                .padding(8)
        }
    }

    private func load() async {
        let range = module.config.range
        let missing = symbols.filter { feed.chart(symbol: $0, range: range) == nil }
        guard !missing.isEmpty else { return }
        loadError = await CompareData.load(missing, range: range, feed: feed)
    }
}

/// Lines named at their ends. The x axis counts shared dates, so closed hours leave no gap.
private struct CompareChart: View {
    let lines: [CompareLine]
    let range: ChartRange
    let isSmall: Bool
    @Binding var selectedX: Double?

    @State private var width: CGFloat = 320
    @ScaledMetric(relativeTo: .caption) private var fullLabelWidth: CGFloat = 108
    @ScaledMetric(relativeTo: .caption) private var labelHeight: CGFloat = 15

    init(lines: [CompareLine], range: ChartRange, isSmall: Bool = false, selectedX: Binding<Double?>) {
        self.lines = lines
        self.range = range
        self.isSmall = isSmall
        _selectedX = selectedX
    }

    private var labelWidth: CGFloat { min(fullLabelWidth, width * 0.5) }
    private var count: Int { lines.first?.points.count ?? 0 }

    private var yDomain: ClosedRange<Double> {
        var values: [Double] = [0]
        for line in lines { values += line.points.map(\.value) }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = high > low ? (high - low) * 0.08 : 1
        return (low - pad)...(high + pad)
    }

    private var selectedIndex: Int? {
        guard let selectedX, count > 0 else { return nil }
        return min(max(Int(selectedX.rounded()), 0), count - 1)
    }

    var body: some View {
        chart
            .chartXScale(domain: 0...Double(max(1, count - 1)), range: .plotDimension(endPadding: labelWidth))
            .chartYScale(domain: yDomain)
            .chartXSelection(value: $selectedX)
            .chartXAxis(.hidden)
            .chartYAxis {
                if !isSmall {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine().foregroundStyle(Theme.line)
                        AxisValueLabel {
                            if let number = value.as(Double.self) {
                                Text("\(number.formatted(.number.precision(.fractionLength(0...1))))%")
                                    .font(.mtsData)
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    endLabels(proxy: proxy, geometry: geometry)
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                width = newWidth
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary)
    }

    private var chart: some View {
        Chart {
            RuleMark(y: .value("Start", 0.0))
                .foregroundStyle(Theme.line)
                .lineStyle(StrokeStyle(lineWidth: 1))
            ForEach(lines) { line in
                ForEach(Array(line.points.enumerated()), id: \.offset) { pair in
                    LineMark(x: .value("Time", Double(pair.offset)), y: .value("Change", pair.element.value),
                             series: .value("Symbol", line.symbol))
                        .foregroundStyle(CompareStyle.color(line.slot))
                        .lineStyle(CompareStyle.stroke(line.slot))
                }
            }
            if let selectedIndex {
                RuleMark(x: .value("Selected", Double(selectedIndex)))
                    .foregroundStyle(Theme.accentMark)
            }
        }
    }

    @ViewBuilder private func endLabels(proxy: ChartProxy, geometry: GeometryProxy) -> some View {
        if let anchor = proxy.plotFrame {
            let plot = geometry[anchor]
            let wanted: [Double] = lines.map { line -> Double in
                Double(proxy.position(forY: line.last) ?? 0)
            }
            let half = Double(labelHeight) / 2
            let placed = ChartMath.spread(wanted, gap: Double(labelHeight), lower: half,
                                          upper: max(half, Double(plot.height) - half))
            ForEach(Array(lines.enumerated()), id: \.element.id) { pair in
                endLabel(pair.element)
                    .frame(width: max(0, labelWidth - 2), height: labelHeight, alignment: .leading)
                    .position(x: plot.maxX - labelWidth / 2 + 1, y: plot.minY + CGFloat(placed[pair.offset]))
            }
        }
    }

    private func endLabel(_ line: CompareLine) -> some View {
        HStack(spacing: 3) {
            LineSwatch(slot: line.slot)
            Text("\(line.symbol) \(percent(line.last))")
                .font(.mtsData)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    private func percent(_ value: Double) -> String {
        isSmall ? String(format: "%+.0f%%", value) : Fmt.percent(value)
    }

    private var summary: String {
        let parts = lines.map { "\($0.symbol) \(Fmt.percent($0.last))" }
        return "Percent change over \(range.rawValue). " + parts.joined(separator: ", ")
    }
}

/// A short piece of the line, to tie a name to its dash pattern.
private struct LineSwatch: View {
    let slot: Int

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 1))
            path.addLine(to: CGPoint(x: 16, y: 1))
        }
        .stroke(CompareStyle.color(slot), style: CompareStyle.stroke(slot))
        .frame(width: 16, height: 2)
        .accessibilityHidden(true)
    }
}

struct CompareDetail: View {
    private let module: Module
    @Environment(FeedStore.self) private var feed
    @Environment(BoardStore.self) private var boards
    @State private var range: ChartRange
    @State private var selectedX: Double? = nil
    @State private var newSymbol = ""
    @State private var loadError: String? = nil
    @ScaledMetric(relativeTo: .caption) private var chartHeight: CGFloat = 280

    init(module: Module) {
        self.module = module
        _range = State(initialValue: module.config.range)
    }

    private var owner: Board? {
        boards.boards.first { board in board.modules.contains { $0.id == module.id } }
    }

    private var current: Module { owner?.modules.first { $0.id == module.id } ?? module }
    private var symbols: [String] { Array(current.config.symbols.prefix(compareLimit)) }

    var body: some View {
        let lines = CompareData.lines(symbols: symbols, range: range, feed: feed)
        VStack(alignment: .leading, spacing: Theme.gap) {
            rangePicker
            chartArea(lines)
            table(lines)
            editor
            if let loadError {
                Text(loadError).font(.mtsCaption).foregroundStyle(Theme.muted)
            }
            Text("Price change only. Prices may be delayed. Not investment advice.")
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
        }
        .padding(Theme.gutter)
        .task(id: "\(symbols.joined(separator: ","))|\(range.rawValue)") { await load() }
    }

    private var rangePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.gap) {
                ForEach(ChartRange.allCases) { option in
                    Button(option.rawValue) {
                        selectedX = nil
                        range = option
                    }
                    .buttonStyle(SquareButtonStyle(isOn: option == range))
                    .accessibilityAddTraits(option == range ? .isSelected : [])
                }
            }
        }
    }

    private func selectedIndex(_ lines: [CompareLine]) -> Int? {
        let count = lines.first?.points.count ?? 0
        guard let selectedX, count > 0 else { return nil }
        return min(max(Int(selectedX.rounded()), 0), count - 1)
    }

    @ViewBuilder private func chartArea(_ lines: [CompareLine]) -> some View {
        if symbols.isEmpty {
            TileMessage(text: "Add a symbol below.")
        } else if (lines.first?.points.count ?? 0) < 2 {
            TileMessage(text: loadError == nil ? "Loading" : "No shared history to draw.")
        } else {
            Text(caption(lines))
                .font(.mtsData)
                .foregroundStyle(Theme.muted)
            CompareChart(lines: lines, range: range, selectedX: $selectedX)
                .frame(height: min(chartHeight, 420))
        }
    }

    private func caption(_ lines: [CompareLine]) -> String {
        guard let points = lines.first?.points, let start = points.first else { return "" }
        if let index = selectedIndex(lines) { return "At \(dateText(points[index].date))" }
        return "Change since \(dateText(start.date)). Drag to inspect."
    }

    private func dateText(_ date: Date) -> String {
        switch range {
        case .day, .week: date.formatted(date: .abbreviated, time: .shortened)
        case .month, .year, .fiveYears: date.formatted(date: .abbreviated, time: .omitted)
        }
    }

    private func table(_ lines: [CompareLine]) -> some View {
        let index = selectedIndex(lines)
        return VStack(spacing: 0) {
            ForEach(Array(symbols.enumerated()), id: \.element) { pair in
                let line = lines.first { $0.symbol == pair.element }
                let value: Double? = line.map { found -> Double in
                    if let index, found.points.indices.contains(index) { return found.points[index].value }
                    return found.last
                }
                row(symbol: pair.element, slot: pair.offset, value: value)
                Hairline()
            }
        }
    }

    private func row(symbol: String, slot: Int, value: Double?) -> some View {
        HStack(spacing: Theme.gap) {
            LineSwatch(slot: slot)
            Text(symbol).font(.mtsFigure).foregroundStyle(Theme.ink)
            Spacer(minLength: 4)
            if let value {
                Text(Fmt.percent(value)).font(.mtsFigure).foregroundStyle(Theme.change(value))
            } else {
                Text("No data").font(.mtsCaption).foregroundStyle(Theme.muted)
            }
            Button {
                remove(symbol)
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(Theme.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(symbol)")
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder private var editor: some View {
        if symbols.count < compareLimit {
            HStack(spacing: Theme.gap) {
                TextField("Add symbol", text: $newSymbol)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { add() }
                    .font(.mtsFigure)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(Theme.surface)
                    .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
                Button("Add") { add() }
                    .buttonStyle(SquareButtonStyle())
                    .disabled(cleaned.isEmpty || symbols.contains(cleaned))
            }
        } else {
            Text("Five symbols is the most. Remove one to add another.")
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
        }
    }

    private var cleaned: String { newSymbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }

    private func add() {
        let symbol = cleaned
        guard !symbol.isEmpty, !symbols.contains(symbol), symbols.count < compareLimit else { return }
        save(symbols + [symbol])
        newSymbol = ""
    }

    private func remove(_ symbol: String) {
        save(symbols.filter { $0 != symbol })
    }

    private func save(_ list: [String]) {
        guard let owner else { return }
        var changed = current
        changed.config.symbols = list
        selectedX = nil
        boards.updateModule(changed, on: owner.id)
    }

    private func load() async {
        loadError = nil
        loadError = await CompareData.load(symbols, range: range, feed: feed)
    }
}
