import SwiftUI

/// Board codes and add, at the bottom of a compact display.
struct BoardStrip: View {
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: Theme.gap) {
                tabs
                Button { shell.sheet = .newBoard } label: { Image(systemName: "plus") }
                    .buttonStyle(SquareButtonStyle())
                    .accessibilityLabel("Add board")
                    .accessibilityIdentifier("board.add")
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
                if let id { proxy.scrollTo(id, anchor: .center) }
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
            Text(board.code)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: fills ? .infinity : nil)
        }
        .buttonStyle(BoardTabStyle(isOn: isOn, fill: Theme.tint(for: board), label: Theme.onTint(for: board),
                                   edge: Theme.tintHex(board) == nil ? Theme.accentEdge : Theme.tintMark(for: board)))
        .overlay(alignment: .topTrailing) {
            if unread {
                Rectangle()
                    .fill(isOn ? Theme.onTint(for: board) : Theme.tintMark(for: board))
                    .frame(width: 6, height: 6)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(board.name)
        .accessibilityValue(unread ? "Unread analysis" : "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("board.tab.\(board.code)")
    }
}

/// `SquareButtonStyle` with the selected state in the board's own color.
private struct BoardTabStyle: ButtonStyle {
    let isOn: Bool
    let fill: Color
    let label: Color
    /// Keeps a pale or dark fill visible against the strip.
    let edge: Color

    func makeBody(configuration: Configuration) -> some View {
        BoardTabFace(configuration: configuration, isOn: isOn, fill: fill, label: label, edge: edge)
    }
}

/// A view of its own so that theme changes redraw the tab.
private struct BoardTabFace: View {
    let configuration: ButtonStyleConfiguration
    let isOn: Bool
    let fill: Color
    let label: Color
    let edge: Color

    var body: some View {
        configuration.label
            .font(.mtsHeadline)
            .foregroundStyle(isOn ? label : Theme.ink)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .background(isOn ? fill : configuration.isPressed ? Theme.raised : Theme.surface)
            .overlay(Rectangle().strokeBorder(isOn ? edge : Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
    }
}
