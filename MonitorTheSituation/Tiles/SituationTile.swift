import SwiftUI

/// The highest scoring development in the latest report that uses this module's items.
@MainActor
private func topDevelopment(_ items: [SignalItem], _ report: SitRep?) -> Development? {
    let ids = Set(items.map(\.id))
    return report?.developments
        .filter { development in development.itemIDs.contains { ids.contains($0) } }
        .max { $0.score < $1.score }
}

private struct SituationHeading: View {
    let development: Development

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            StatusTag(status: development.status)
            Text(development.title)
                .font(.mtsHeadline)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.raised)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Top development, \(development.status.label). \(development.title)")
    }
}

struct SituationTile: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let items = feed.items(for: module, on: board)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                if let development = topDevelopment(items, feed.latestReport(board.id)) {
                    SituationHeading(development: development)
                    Hairline()
                }
                TileFittingRows(items: items) { item in
                    TileHeadlineRow(item: item)
                }
            }
        } else if module.config.query.isEmpty {
            TileMessage(text: "Add a search query in the module settings.")
        } else {
            TileMessage(text: TileText.empty(isLoading: feed.refreshing.contains(board.id),
                                             error: feed.moduleErrors[module.id],
                                             fallback: TileText.waiting))
        }
    }
}

struct SituationDetail: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let items = feed.items(for: module, on: board)
        if items.isEmpty {
            TileMessage(text: module.config.query.isEmpty
                        ? "Add a search query in the module settings." : TileText.waiting)
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let development = topDevelopment(items, feed.latestReport(board.id)) {
                    SituationHeading(development: development)
                    Hairline()
                }
                ForEach(items) { item in
                    TileHeadlineRow(item: item, showsSummary: true)
                    Hairline()
                }
            }
        }
    }
}
