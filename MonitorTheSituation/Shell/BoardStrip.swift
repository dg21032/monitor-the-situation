import SwiftUI

/// Board codes, overview and add, at the bottom of a compact display.
struct BoardStrip: View {
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: Theme.gap) {
                tabs
                Button { shell.sheet = .overview } label: { Image(systemName: "square.grid.2x2") }
                    .buttonStyle(SquareButtonStyle())
                    .accessibilityLabel("Overview")
                Button { shell.sheet = .newBoard } label: { Image(systemName: "plus") }
                    .buttonStyle(SquareButtonStyle())
                    .accessibilityLabel("Add board")
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, Theme.gap)
        }
        .background(Theme.background)
    }

    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(boards.boards) { board in
                        BoardTab(board: board).id(board.id)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: boards.selectedID, initial: true) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }
}

struct BoardTab: View {
    let board: Board
    /// Takes the full width, so that a column of tabs lines up.
    let fills: Bool
    @Environment(BoardStore.self) private var boards
    @Environment(FeedStore.self) private var feed

    init(board: Board, fills: Bool = false) {
        self.board = board
        self.fills = fills
    }

    var body: some View {
        let isOn = boards.selectedID == board.id
        let unread = feed.hasUnread(board.id)
        Button {
            boards.select(board.id)
        } label: {
            Text(board.code).frame(maxWidth: fills ? .infinity : nil)
        }
        .buttonStyle(SquareButtonStyle(isOn: isOn))
        .overlay(alignment: .topTrailing) {
            if unread {
                Rectangle()
                    .fill(isOn ? Theme.onAccent : Theme.accentMark)
                    .frame(width: 6, height: 6)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(board.name)
        .accessibilityValue(unread ? "Unread analysis" : "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
