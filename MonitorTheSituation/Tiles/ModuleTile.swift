import SwiftUI

struct ModuleTile: View {
    let module: Module
    let board: Board
    var onOpen: () -> Void

    @Environment(FeedStore.self) private var feed
    @Environment(LibraryStore.self) private var library
    @Environment(BoardStore.self) private var boards

    init(module: Module, board: Board, onOpen: @escaping () -> Void) {
        self.module = module
        self.board = board
        self.onOpen = onOpen
    }

    private var current: Module { boards.currentModule(module, on: board) }

    private var staleDetail: String? {
        guard feed.moduleErrors[module.id] != nil,
              feed.tileHasData(current, on: board, positions: library.positions) else { return nil }
        return "Stale"
    }

    var body: some View {
        TilePanel(title: current.title, detail: staleDetail, priority: current.priority,
                  isLoading: feed.refreshing.contains(board.id)) {
            content
        }
        .contentShape(Rectangle())
        .onTapGesture { onOpen() }
        .overlay(alignment: .top) { titleButton }
    }

    private var titleButton: some View {
        Button {
            onOpen()
        } label: {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(titleLabel)
    }

    private var titleLabel: String {
        var label = "Open \(current.title)"
        if current.priority == .primary { label += ", priority 1" }
        if staleDetail != nil { label += ", stale" }
        return label
    }

    private var compareMessage: some View {
        ProMessage("Compare shows up to five symbols on one chart.", feature: .research)
    }

    @ViewBuilder private var content: some View {
        switch current.kind {
        case .watchlist: WatchlistTile(module: current, board: board)
        case .portfolio: PortfolioTile(module: current, board: board)
        case .chart: ChartTile(module: current, board: board)
        case .compare:
            if ProStore.shared.isPro { CompareTile(module: current, board: board) } else { compareMessage }
        case .world: WorldTile(module: current, board: board)
        case .calendar: CalendarTile(module: current)
        case .feed: FeedTile(module: current, board: board)
        case .situation: SituationTile(module: current, board: board)
        case .media: MediaTile(module: current, board: board)
        case .traffic: TrafficTile(module: current)
        case .hazards: HazardsTile(module: current, board: board)
        case .volume: VolumeTile(module: current, board: board)
        case .clocks: ClocksTile(module: current)
        case .notes: NotesTile(module: current)
        }
    }
}
