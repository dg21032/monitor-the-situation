import SwiftUI

private struct WatchRow: Identifiable {
    let id: String
    let quote: Quote?
}

@MainActor
private func watchRows(_ module: Module, _ feed: FeedStore) -> [WatchRow] {
    var seen = Set<String>()
    return module.config.symbols
        .filter { seen.insert($0).inserted }
        .map { WatchRow(id: $0, quote: feed.quotes[$0]) }
}

struct WatchlistTile: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let rows = watchRows(module, feed)
        if rows.isEmpty {
            TileMessage(text: "Add symbols in the module settings.")
        } else if !rows.contains(where: { $0.quote != nil }) {
            TileMessage(text: TileText.empty(isLoading: feed.refreshing.contains(board.id),
                                             error: feed.moduleErrors[module.id],
                                             fallback: TileText.waiting))
        } else {
            GeometryReader { proxy in
                TileFittingRows(items: rows, maxCount: 20) { row in
                    WatchlistRowView(symbol: row.id, quote: row.quote, isNarrow: proxy.size.width < 280)
                }
            }
        }
    }
}

struct WatchlistDetail: View {
    private let module: Module
    @Environment(FeedStore.self) private var feed
    @Environment(ShellState.self) private var shell

    init(module: Module) {
        self.module = module
    }

    var body: some View {
        let rows = watchRows(module, feed)
        if rows.isEmpty {
            TileMessage(text: "Add symbols in the module settings.")
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { row in
                    openButton(row)
                    Hairline()
                }
            }
        }
    }

    private func openButton(_ row: WatchRow) -> some View {
        Button {
            shell.sheet = .company(symbol: row.id)
        } label: {
            WatchlistRowView(symbol: row.id, quote: row.quote, isNarrow: false)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the company page")
    }
}

private struct WatchlistRowView: View {
    let symbol: String
    let quote: Quote?
    let isNarrow: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    init(symbol: String, quote: Quote?, isNarrow: Bool) {
        self.symbol = symbol
        self.quote = quote
        self.isNarrow = isNarrow
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    symbolText
                    figures(alignment: .leading)
                }
            } else {
                HStack(spacing: 8) {
                    names
                    Spacer(minLength: 4)
                    if let quote, !isNarrow, quote.points.count > 1 {
                        TileSparkline(values: quote.points.map(\.value))
                            .stroke(Theme.change(quote.change), lineWidth: 1)
                            .frame(width: 48, height: 18)
                    }
                    figures(alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var symbolText: some View {
        Text(symbol).font(.mtsFigure).foregroundStyle(Theme.ink).lineLimit(1)
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: 1) {
            symbolText
            if let quote, !isNarrow {
                Text(quote.name).font(.mtsCaption).foregroundStyle(Theme.muted).lineLimit(1)
            }
        }
    }

    @ViewBuilder private func figures(alignment: HorizontalAlignment) -> some View {
        if let quote {
            VStack(alignment: alignment, spacing: 1) {
                Text(Fmt.price(quote.price)).font(.mtsFigure).foregroundStyle(Theme.ink)
                Text(Fmt.percent(quote.changePercent)).font(.mtsData).foregroundStyle(Theme.change(quote.change))
            }
            .lineLimit(1)
            .fixedSize()
        } else {
            Text("No data").font(.mtsCaption).foregroundStyle(Theme.muted)
        }
    }

    private var spoken: String {
        guard let quote else { return "\(symbol), no data" }
        return "\(quote.name), \(symbol), \(Fmt.price(quote.price)), \(Fmt.percent(quote.changePercent))"
    }
}

struct TileSparkline: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1, let low = values.min(), let high = values.max() else { return path }
        let spread = high - low
        let step = rect.width / CGFloat(values.count - 1)
        for (index, value) in values.enumerated() {
            let fraction = spread == 0 ? 0.5 : (value - low) / spread
            let point = CGPoint(x: rect.minX + CGFloat(index) * step,
                                y: rect.maxY - CGFloat(fraction) * rect.height)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}
