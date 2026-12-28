import SwiftUI

struct FeedTile: View {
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
            TileFittingRows(items: items) { item in
                TileHeadlineRow(item: item)
            }
        } else if module.config.sourceIDs.isEmpty {
            TileMessage(text: "Add outlets in the module settings.")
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

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let items = feed.items(for: module, on: board)
        if items.isEmpty {
            TileMessage(text: module.config.sourceIDs.isEmpty
                        ? "Add outlets in the module settings." : TileText.waiting)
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
