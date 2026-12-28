import SwiftUI

private enum StreamEntry: Identifiable {
    case report(SitRep)
    case dump(InfoDump)

    var id: UUID {
        switch self {
        case .report(let report): report.id
        case .dump(let dump): dump.id
        }
    }

    var date: Date {
        switch self {
        case .report(let report): report.createdAt
        case .dump(let dump): dump.receivedAt
        }
    }

    var isReport: Bool {
        if case .report = self { return true }
        return false
    }

    /// Newest first. A report sits above the dump it analyzed, which shares its time.
    static func timeline(reports: [SitRep], dumps: [InfoDump]) -> [StreamEntry] {
        let all = reports.map { StreamEntry.report($0) } + dumps.map { StreamEntry.dump($0) }
        return all.sorted { first, second in
            if first.date != second.date { return first.date > second.date }
            return first.isReport && !second.isReport
        }
    }
}

struct StreamView: View {
    let board: Board

    @Environment(FeedStore.self) private var feed
    /// Reports the reader opened or closed, away from the default of newest open.
    @State private var toggled: Set<UUID> = []
    @State private var fullDumps: Set<UUID> = []

    init(board: Board) {
        self.board = board
    }

    var body: some View {
        let state = feed.state(board.id)
        let entries = StreamEntry.timeline(reports: state.reports, dumps: state.dumps)
        let byID = Dictionary(state.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.gutter) {
                if entries.isEmpty {
                    TileMessage(text: feed.refreshing.contains(board.id)
                                ? "Loading" : "No reports yet. Refresh the board to file the first one.")
                }
                ForEach(entries) { entry in
                    switch entry {
                    case .report(let report):
                        reportBlock(report, isNewest: report.id == state.reports.first?.id)
                    case .dump(let dump):
                        dumpBlock(dump, items: dump.itemIDs.compactMap { byID[$0] })
                    }
                }
            }
            .padding(Theme.gutter)
        }
        .background(Theme.background)
    }

    private func reportBlock(_ report: SitRep, isNewest: Bool) -> some View {
        let isExpanded = isNewest != toggled.contains(report.id)
        return VStack(alignment: .leading, spacing: 0) {
            SitRepCard(report: report, board: board, isExpanded: isExpanded)
            Button(isExpanded ? "Show less" : "Show full report") {
                if toggled.contains(report.id) {
                    toggled.remove(report.id)
                } else {
                    toggled.insert(report.id)
                }
            }
            .buttonStyle(SquareButtonStyle())
        }
    }

    private func dumpBlock(_ dump: InfoDump, items: [SignalItem]) -> some View {
        let showsAll = fullDumps.contains(dump.id)
        let visible = showsAll ? items : Array(items.prefix(5))
        return VStack(alignment: .leading, spacing: 0) {
            Text(heading(dump))
                .font(.mtsHeadline)
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            ForEach(visible) { item in
                TileHeadlineRow(item: item)
                Hairline()
            }
            if !showsAll && items.count > 5 {
                Button("Show all \(items.count)") {
                    fullDumps.insert(dump.id)
                }
                .buttonStyle(SquareButtonStyle())
                .padding(.top, Theme.gap)
                .padding(.leading, 10)
            }
        }
        .padding(.leading, 8)
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.line).frame(width: 1)
        }
    }

    private func heading(_ dump: InfoDump) -> String {
        let count = dump.itemIDs.count
        let time = Calendar.current.isDateInToday(dump.receivedAt)
            ? Fmt.clock(dump.receivedAt)
            : dump.receivedAt.formatted(date: .abbreviated, time: .shortened)
        return "\(count) new \(count == 1 ? "item" : "items"), \(time)"
    }
}
