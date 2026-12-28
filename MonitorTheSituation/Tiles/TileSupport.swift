import SwiftUI

/// Shows the largest number of rows that fit, so a row is never cut in half.
struct TileFittingRows<Item: Identifiable, Row: View>: View {
    private let items: [Item]
    private let maxCount: Int
    private let row: (Item) -> Row

    init(items: [Item], maxCount: Int = 12, @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.maxCount = maxCount
        self.row = row
    }

    private var counts: [Int] {
        let top = max(1, min(items.count, maxCount))
        return Array(stride(from: top, through: 1, by: -1))
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            ForEach(counts, id: \.self) { count in
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(items.prefix(count))) { item in
                        row(item)
                        Hairline()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Headline, outlet and age. Opens the item when it has a link.
struct TileHeadlineRow: View {
    private let item: SignalItem
    private let showsSummary: Bool
    @Environment(\.openURL) private var openURL
    @State private var article: SignalItem?

    init(item: SignalItem, showsSummary: Bool = false) {
        self.item = item
        self.showsSummary = showsSummary
    }

    var body: some View {
        if let url = item.url {
            Button {
                if item.kind == .article { article = item } else { openURL(url) }
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(item.kind == .article ? [] : .isLink)
            .sheet(item: $article) { ArticleView(item: $0) }
        } else {
            label
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        }
    }

    private var spoken: String {
        "\(item.title). \(item.sourceName), \(Fmt.age(item.publishedAt))"
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
                .font(.mtsBody)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if showsSummary && !item.summary.isEmpty {
                Text(item.summary)
                    .font(.mtsCaption)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            HStack(spacing: 6) {
                Text(item.sourceName).font(.mtsCaption).lineLimit(1)
                Text(Fmt.age(item.publishedAt)).font(.mtsData).lineLimit(1)
            }
            .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The line shown in place of content that is not there.
enum TileText {
    static func empty(isLoading: Bool, error: String?, fallback: String) -> String {
        if isLoading { return "Loading" }
        return error ?? fallback
    }

    static let waiting = "Nothing here yet. Refresh the board."
}

extension FeedStore {
    /// Whether a module has anything cached to draw.
    func tileHasData(_ module: Module, on board: Board, positions: [Position]) -> Bool {
        switch module.kind {
        case .watchlist:
            return module.config.symbols.contains { quotes[$0] != nil }
        case .portfolio:
            return positions.contains { quotes[$0.symbol] != nil }
        case .chart:
            guard let symbol = module.config.symbols.first else { return false }
            return chart(symbol: symbol, range: module.config.range) != nil
        case .compare:
            return module.config.symbols.contains { chart(symbol: $0, range: module.config.range) != nil }
        case .world:
            return WorldMarkets.symbols.contains { quotes[$0] != nil }
        case .feed, .situation, .media, .hazards:
            return !items(for: module, on: board).isEmpty
        case .volume:
            return !(volumes[module.config.query] ?? []).isEmpty
        case .calendar, .traffic, .clocks, .notes:
            return true
        }
    }
}

extension BoardStore {
    /// The stored copy of a module, which may be newer than the one a view was given.
    func currentModule(_ module: Module, on board: Board) -> Module {
        self.board(board.id)?.modules.first { $0.id == module.id } ?? module
    }
}
