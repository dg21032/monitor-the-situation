import SwiftUI

struct ModuleDetailView: View {
    let module: Module
    let board: Board

    @Environment(FeedStore.self) private var feed
    @Environment(LibraryStore.self) private var library
    @Environment(BoardStore.self) private var boards

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    private var current: Module { boards.currentModule(module, on: board) }

    var body: some View {
        Group {
            if current.kind == .notes {
                NotesDetail(module: current, board: board)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        statusLine
                        content
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .background(Theme.background)
    }

    @ViewBuilder private var statusLine: some View {
        if feed.refreshing.contains(board.id) {
            status("Loading")
        } else if let error = feed.moduleErrors[current.id] {
            if feed.tileHasData(current, on: board, positions: library.positions) {
                status("Stale. \(error)")
            } else {
                status(error)
            }
        }
    }

    private func status(_ text: String) -> some View {
        Text(text)
            .font(.mtsCaption)
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, 6)
    }

    @ViewBuilder private var content: some View {
        switch current.kind {
        case .watchlist: WatchlistDetail(module: current)
        case .portfolio: PortfolioDetail()
        case .chart: ChartDetail(module: current)
        case .compare:
            if ProStore.shared.isPro {
                CompareDetail(module: current)
            } else {
                ProMessage("Compare shows up to five symbols on one chart.", feature: .research)
            }
        case .world: WorldDetail(module: current, board: board)
        case .calendar: CalendarDetail(module: current)
        case .feed: FeedDetail(module: current, board: board)
        case .situation: SituationDetail(module: current, board: board)
        case .media: MediaDetail(module: current, board: board)
        case .traffic: TrafficDetail(module: current)
        case .hazards: HazardsDetail(module: current, board: board)
        case .volume: VolumeDetail(module: current, board: board)
        case .clocks: ClocksDetail(module: current)
        case .notes: EmptyView()
        }
    }
}
