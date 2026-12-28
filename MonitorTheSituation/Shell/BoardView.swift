import SwiftUI

/// One board on a compact display: Tiles or Stream.
struct BoardView: View {
    let board: Board
    let isOnScreen: Bool
    @Environment(ShellState.self) private var shell

    init(board: Board, isOnScreen: Bool) {
        self.board = board
        self.isOnScreen = isOnScreen
    }

    private var showsStream: Bool { shell.streamBoards.contains(board.id) }

    var body: some View {
        VStack(spacing: 0) {
            modeSwitch
            if showsStream {
                StreamPane(board: board, isOnScreen: isOnScreen)
            } else {
                BoardPane(board: board, columns: 2) {
                    shell.streamBoards.insert(board.id)
                }
            }
        }
    }

    private var modeSwitch: some View {
        HStack(spacing: 0) {
            modeButton("Tiles", isOn: !showsStream) { shell.streamBoards.remove(board.id) }
            modeButton("Stream", isOn: showsStream) { shell.streamBoards.insert(board.id) }
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, Theme.gap)
    }

    private func modeButton(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(SquareButtonStyle(isOn: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The summary bar above the module grid.
struct BoardPane: View {
    let board: Board
    /// Nil picks 4 columns when there is room for them and 2 otherwise.
    var columns: Int?
    let onOpenReport: () -> Void

    @Environment(FeedStore.self) private var feed
    @Environment(ShellState.self) private var shell
    @Environment(BoardStore.self) private var boards
    @Environment(VisitStore.self) private var visits
    @State private var width: CGFloat = 0
    @State private var isScrolling = false

    init(board: Board, columns: Int? = nil, onOpenReport: @escaping () -> Void) {
        self.board = board
        self.columns = columns
        self.onOpenReport = onOpenReport
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gap) {
                if board.id == boards.selectedID && visits.anchors[board.id] != nil {
                    CatchUpCard(board: board)
                        .environment(\.isBoardScrolling, isScrolling)
                }
                SitRepSummaryBar(report: feed.latestReport(board.id), onOpen: onOpenReport)
                if board.modules.isEmpty {
                    emptyMessage
                } else {
                    BoardGrid(board: board, columns: columns ?? (width >= 600 ? 4 : 2))
                }
            }
            .padding(Theme.gutter)
        }
        .refreshable { await feed.refresh(board) }
        .onScrollPhaseChange { _, phase in
            isScrolling = phase != .idle
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width = newWidth
        }
    }

    private var emptyMessage: some View {
        TileMessage(text: "This board has no modules. Add one to start.", actionTitle: "Edit board") {
            shell.sheet = .editBoard(board.id)
        }
    }
}

/// The Stream, marking the board seen only while it is actually on screen.
struct StreamPane: View {
    let board: Board
    let isOnScreen: Bool
    @Environment(FeedStore.self) private var feed
    @Environment(\.scenePhase) private var scenePhase

    init(board: Board, isOnScreen: Bool) {
        self.board = board
        self.isOnScreen = isOnScreen
    }

    var body: some View {
        StreamView(board: board)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: seenKey, initial: true) { _, key in
                if key.isVisible { feed.markSeen(board.id) }
            }
    }

    private var seenKey: SeenKey {
        SeenKey(isVisible: isOnScreen && scenePhase == .active, reportID: feed.latestReport(board.id)?.id)
    }

    private struct SeenKey: Equatable {
        var isVisible: Bool
        var reportID: UUID?
    }
}
