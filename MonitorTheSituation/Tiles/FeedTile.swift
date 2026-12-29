import SwiftUI

@MainActor
private func missingSources(_ module: Module, _ library: LibraryStore) -> String? {
    if module.config.sourceIDs.isEmpty { return "Add outlets in the module settings." }
    if module.config.sourceIDs == [SourceCatalog.allCustom], library.customSources.isEmpty {
        return "Add the outlets you read in Settings, under Custom RSS sources."
    }
    return nil
}

struct FeedTile: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed
    @Environment(LibraryStore.self) private var library

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let items = feed.items(for: module, on: board)
        if !items.isEmpty {
            TileFittingRows(items: items) { item in
                TileHeadlineRow(item: item)
            }
        } else if let missing = missingSources(module, library) {
            TileMessage(text: missing)
        } else {
            TileMessage(text: TileText.empty(isLoading: feed.refreshing.contains(board.id),
                                             error: feed.moduleErrors[module.id],
                                             fallback: TileText.waiting))
        }
    }
}

struct FeedDetail: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed
    @Environment(LibraryStore.self) private var library

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let items = feed.items(for: module, on: board)
        if items.isEmpty {
            TileMessage(text: missingSources(module, library) ?? TileText.waiting)
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(items) { item in
                    TileHeadlineRow(item: item, showsSummary: true)
                    Hairline()
                }
            }
        }
    }
}
