import SwiftUI

/// Inner display: rail, then the board with its Brief or a second board beside it.
struct DuoShell: View {
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0

    var body: some View {
        NavigationStack {
            layout
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if boards.isFocused { ExitFocusBar() }
                }
                .background(Theme.background.ignoresSafeArea())
                .modifier(BoardChrome(isWide: true))
        }
        .onAppear { showBriefIfReading() }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: boards.selectedID)
    }

    /// Someone who was on the Brief before unfolding finds it beside the tiles.
    private func showBriefIfReading() {
        if let id = boards.selectedID, shell.briefBoards.contains(id) {
            shell.hidesSecondary = false
        }
    }

    /// Where room is short, the rail drops the buttons that the toolbar also has.
    private var isTight: Bool { width < 760 || typeSize.isAccessibilitySize }

    private var layout: some View {
        HStack(spacing: 0) {
            if !boards.isFocused {
                DuoRail(isTight: isTight)
                Rectangle().fill(Theme.line).frame(width: 1).ignoresSafeArea(edges: .bottom)
            }
            if let board = boards.selected {
                panes(board)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width = newWidth
        }
    }

    @ViewBuilder private func panes(_ board: Board) -> some View {
        if shell.hidesSecondary && !boards.isFocused {
            primary(board)
        } else {
            FoldSplit {
                primary(board)
            } secondary: {
                secondary(board)
            }
        }
    }

    private func primary(_ board: Board) -> some View {
        Group {
            if let detail = shell.detail {
                ModuleFocusView(ref: detail)
            } else {
                BoardPane(board: board) {
                    boards.pairedID = nil
                    shell.hidesSecondary = false
                }
                .id(board.id)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func secondary(_ board: Board) -> some View {
        if !boards.isFocused, let other = boards.paired {
            PairedPane(board: other)
                .id(other.id)
        } else {
            BriefPane(board: board, isOnScreen: true)
                .id(board.id)
                .transition(.opacity)
        }
    }
}

/// A second board beside the first.
private struct PairedPane: View {
    let board: Board
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.gap) {
                Text(board.name).font(.mtsHeadline).foregroundStyle(Theme.ink).lineLimit(2)
                RefreshAgeLabel(boardID: board.id)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.gutter)
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Hairline()
            BoardPane(board: board) {
                // Its analysis lives beside it, so make it the main board.
                boards.pairedID = nil
                shell.hidesSecondary = false
                boards.select(board.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DuoRail: View {
    let isTight: Bool
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell
    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 68

    var body: some View {
        VStack(spacing: Theme.gap) {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(boards.boards) { board in
                        BoardTab(board: board, fills: true)
                    }
                }
            }
            .scrollIndicators(.hidden)
            if !isTight {
                railButton("square.grid.2x2", label: "Overview", id: "rail.overview") { shell.sheet = .overview }
            }
            railButton("plus", label: "Add board", id: "rail.add") { shell.sheet = .newBoard }
            if !isTight {
                railButton("gearshape", label: "Settings", id: "rail.settings") { shell.sheet = .settings }
            }
        }
        .padding(.vertical, Theme.gap)
        .padding(.horizontal, 4)
        .frame(width: width)
    }

    private func railButton(_ symbol: String, label: String, id: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(maxWidth: .infinity)
        }
        .buttonStyle(SquareButtonStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}
