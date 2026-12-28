import SwiftUI

/// Inner display: rail, then the board with its Stream or a second board beside it.
struct DuoShell: View {
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            if !boards.isFocused {
                DuoRail()
                Rectangle().fill(Theme.line).frame(width: 1).ignoresSafeArea()
            }
            if let board = boards.selected {
                VStack(spacing: 0) {
                    DuoTopBar(board: board)
                    Hairline()
                    panes(board)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if boards.isFocused { ExitFocusBar() }
        }
        .background(Theme.background.ignoresSafeArea())
        .background { KeyboardCommands() }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: boards.selectedID)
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
            StreamPane(board: board, isOnScreen: true)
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
                Text(board.name).font(.mtsHeadline).foregroundStyle(Theme.ink).lineLimit(1)
                RefreshAgeLabel(boardID: board.id)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.gutter)
            .frame(minHeight: 44)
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
            railButton("square.grid.2x2", label: "Overview") { shell.sheet = .overview }
            railButton("plus", label: "Add board") { shell.sheet = .newBoard }
            railButton("gearshape", label: "Settings") { shell.sheet = .settings }
        }
        .padding(.vertical, Theme.gap)
        .padding(.horizontal, 4)
        .frame(width: width)
    }

    private func railButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(maxWidth: .infinity)
        }
        .buttonStyle(SquareButtonStyle())
        .accessibilityLabel(label)
    }
}

private struct DuoTopBar: View {
    let board: Board
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell

    var body: some View {
        HStack(spacing: Theme.gap) {
            Text(board.name).font(.mtsTitle).foregroundStyle(Theme.ink).lineLimit(1)
            RefreshAgeLabel(boardID: board.id)
            Spacer(minLength: Theme.gap)
            if !boards.isFocused {
                besideMenu
                Button("Focus") { boards.isFocused = true }
                    .buttonStyle(SquareButtonStyle())
            }
            BoardMenu(board: board)
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, Theme.gap)
    }

    private var besideMenu: some View {
        Menu {
            Picker("Show beside", selection: choice) {
                Text("Analysis").tag(BesideChoice.analysis)
                ForEach(boards.boards.filter { $0.id != board.id }) { other in
                    Text(other.name).tag(BesideChoice.board(other.id))
                }
                Text("Nothing").tag(BesideChoice.nothing)
            }
        } label: {
            Text("Show beside")
                .font(.mtsHeadline)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Theme.surface)
                .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
        }
    }

    private var choice: Binding<BesideChoice> {
        Binding(
            get: {
                if shell.hidesSecondary { return .nothing }
                if let other = boards.paired { return .board(other.id) }
                return .analysis
            },
            set: { new in
                switch new {
                case .analysis:
                    boards.pairedID = nil
                    shell.hidesSecondary = false
                case .board(let id):
                    boards.pairedID = id
                    shell.hidesSecondary = false
                case .nothing:
                    boards.pairedID = nil
                    shell.hidesSecondary = true
                }
            }
        )
    }
}

private enum BesideChoice: Hashable {
    case analysis, nothing
    case board(UUID)
}

/// Hardware keyboard shortcuts. The buttons are invisible but stay in the hierarchy.
private struct KeyboardCommands: View {
    @Environment(BoardStore.self) private var boards
    @Environment(\.refreshBoard) private var refreshBoard

    var body: some View {
        VStack {
            Button("Previous board") { boards.selectPrevious() }
                .keyboardShortcut("[", modifiers: .command)
            Button("Next board") { boards.selectNext() }
                .keyboardShortcut("]", modifiers: .command)
            Button("Refresh") {
                if let board = boards.selected { refreshBoard(board) }
            }
            .keyboardShortcut("r", modifiers: .command)
        }
        .opacity(0)
        .accessibilityHidden(true)
    }
}
