import SwiftUI

/// How the world markets screen writes its figures.
enum WorldFormat {
    static func value(_ price: Double, symbol: String, isYield: Bool) -> String {
        if isYield { return String(format: "%.2f%%", price) }
        // Exchange rates near 1 need four places to show a move.
        if symbol.hasSuffix("=X"), abs(price) < 20 { return String(format: "%.4f", price) }
        return Fmt.price(price)
    }

    /// A yield's change in basis points. One point of yield is 100 basis points.
    static func basisPoints(_ change: Double) -> Double {
        let tenths = (change * 1000).rounded()
        return tenths == 0 ? 0 : tenths / 10
    }

    static func change(_ quote: Quote, isYield: Bool) -> String {
        guard isYield else { return Fmt.percent(quote.changePercent) }
        let points = basisPoints(quote.change)
        return points == 0 ? "0.0 bp" : String(format: "%+.1f bp", points)
    }

    /// The number whose sign picks the color, so a change shown as zero is not colored.
    static func direction(_ quote: Quote, isYield: Bool) -> Double {
        isYield ? basisPoints(quote.change) : quote.change
    }
}

private struct WorldRow: Identifiable {
    let id: String
    let name: String
    let isYield: Bool
    let quote: Quote?

    var valueText: String {
        guard let quote else { return "No data" }
        return WorldFormat.value(quote.price, symbol: id, isYield: isYield)
    }

    var spoken: String {
        guard let quote else { return "\(name), no data" }
        var change = WorldFormat.change(quote, isYield: isYield)
        if isYield { change = change.replacingOccurrences(of: "bp", with: "basis points") }
        return "\(name), \(valueText), \(change)"
    }
}

private struct WorldLine: Identifiable {
    let id: String
    let rows: [WorldRow]
}

@MainActor
private func worldRow(_ entry: WorldMarkets.Entry, isYield: Bool, _ feed: FeedStore) -> WorldRow {
    WorldRow(id: entry.symbol, name: entry.name, isYield: isYield, quote: feed.quotes[entry.symbol])
}

/// The first entry of every group, then the second of every group, and so on.
@MainActor
private func interleavedRows(_ feed: FeedStore) -> [WorldRow] {
    let groups = WorldMarkets.groups
    let depth = groups.map(\.entries.count).max() ?? 0
    var result: [WorldRow] = []
    for index in 0..<depth {
        for group in groups where group.entries.indices.contains(index) {
            result.append(worldRow(group.entries[index], isYield: group.isYield, feed))
        }
    }
    return result
}

/// The age of the oldest quote on screen.
private struct WorldFooter: View {
    let dates: [Date]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            Text(text(now: context.date))
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func text(now: Date) -> String {
        if Edition.isStore { return "Daily figures from the US Treasury and the European Central Bank. For information only." }
        guard let oldest = dates.min() else { return "Prices may be delayed." }
        let age = Fmt.age(oldest, now: now)
        let fetched = age == "now" ? "Fetched just now." : "Fetched \(age) ago."
        return "\(fetched) Prices may be delayed."
    }
}

struct WorldTile: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed
    @Environment(\.dynamicTypeSize) private var typeSize

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let rows = interleavedRows(feed)
        if rows.contains(where: { $0.quote != nil }) {
            VStack(spacing: 0) {
                grid(rows)
                WorldFooter(dates: rows.compactMap { $0.quote?.asOf })
                    .lineLimit(2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
            }
        } else {
            TileMessage(text: TileText.empty(isLoading: feed.refreshing.contains(board.id),
                                             error: feed.moduleErrors[module.id],
                                             fallback: TileText.waiting))
        }
    }

    private func grid(_ rows: [WorldRow]) -> some View {
        GeometryReader { proxy in
            let isWide = proxy.size.width >= 340 && !typeSize.isAccessibilitySize
            TileFittingRows(items: lines(rows, columns: isWide ? 2 : 1), maxCount: 16) { line in
                HStack(spacing: 0) {
                    ForEach(line.rows) { row in
                        WorldTileCell(row: row, isStacked: isWide)
                    }
                    if isWide && line.rows.count == 1 {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
            }
        }
    }

    private func lines(_ rows: [WorldRow], columns: Int) -> [WorldLine] {
        stride(from: 0, to: rows.count, by: columns).map { start in
            let slice = Array(rows[start..<min(start + columns, rows.count)])
            return WorldLine(id: slice.first?.id ?? "", rows: slice)
        }
    }
}

private struct WorldTileCell: View {
    let row: WorldRow
    /// Change sits under the value when two columns share the width.
    let isStacked: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    init(row: WorldRow, isStacked: Bool) {
        self.row = row
        self.isStacked = isStacked
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    name
                    value
                    change
                }
            } else {
                HStack(spacing: 6) {
                    name
                    Spacer(minLength: 2)
                    figures
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.spoken)
    }

    @ViewBuilder private var figures: some View {
        if isStacked {
            VStack(alignment: .trailing, spacing: 1) {
                value
                change
            }
            .fixedSize()
        } else {
            HStack(spacing: 8) {
                value
                change
            }
            .fixedSize()
        }
    }

    private var name: some View {
        Text(row.name).font(.mtsCaption).foregroundStyle(Theme.ink).lineLimit(isStacked ? 2 : 1)
    }

    private var value: some View {
        Text(row.valueText)
            .font(.mtsData)
            .foregroundStyle(row.quote == nil ? Theme.muted : Theme.ink)
            .lineLimit(1)
    }

    @ViewBuilder private var change: some View {
        if let quote = row.quote {
            Text(WorldFormat.change(quote, isYield: row.isYield))
                .font(.mtsData)
                .foregroundStyle(Theme.change(WorldFormat.direction(quote, isYield: row.isYield)))
                .lineLimit(1)
        }
    }
}

struct WorldDetail: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed
    @Environment(ShellState.self) private var shell
    @Environment(\.dynamicTypeSize) private var typeSize

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(WorldMarkets.groups) { group in
                section(group)
            }
            WorldFooter(dates: WorldMarkets.symbols.compactMap { feed.quotes[$0]?.asOf })
                .padding(Theme.gutter)
        }
    }

    @ViewBuilder private func section(_ group: WorldMarkets.Group) -> some View {
        Text(group.name)
            .font(.mtsHeadline)
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Theme.gutter)
            .padding(.top, 16)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
        Hairline()
        ForEach(group.entries) { entry in
            button(worldRow(entry, isYield: group.isYield, feed))
            Hairline()
        }
    }

    private func button(_ row: WorldRow) -> some View {
        Button {
            shell.sheet = .company(symbol: row.id)
        } label: {
            columns(row)
                .padding(.horizontal, Theme.gutter)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(row.spoken)
        .accessibilityHint("Opens details")
    }

    /// The change column drops at accessibility sizes. VoiceOver still reads it.
    private func columns(_ row: WorldRow) -> some View {
        HStack(spacing: 8) {
            Text(row.name)
                .font(.mtsBody)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Text(row.valueText)
                .font(.mtsFigure)
                .foregroundStyle(row.quote == nil ? Theme.muted : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if !typeSize.isAccessibilitySize {
                changeColumn(row)
            }
        }
    }

    private func changeColumn(_ row: WorldRow) -> some View {
        Group {
            if let quote = row.quote {
                Text(WorldFormat.change(quote, isYield: row.isYield))
                    .foregroundStyle(Theme.change(WorldFormat.direction(quote, isYield: row.isYield)))
            } else {
                Text("")
            }
        }
        .font(.mtsFigure)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(minWidth: 88, alignment: .trailing)
    }
}
