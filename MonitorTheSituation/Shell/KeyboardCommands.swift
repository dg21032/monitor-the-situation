import SwiftUI

/// Hardware keyboard shortcuts. The buttons are invisible but stay in the hierarchy.
struct KeyboardCommands: View {
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell
    @Environment(\.refreshBoard) private var refreshBoard

    var body: some View {
        VStack {
            Button("Search") { shell.sheet = .command }
                .keyboardShortcut("k", modifiers: .command)
            Button("Previous board") { boards.selectPrevious() }
                .keyboardShortcut("[", modifiers: .command)
            Button("Next board") { boards.selectNext() }
                .keyboardShortcut("]", modifiers: .command)
            Button("Refresh") {
                if let board = boards.selected { refreshBoard(board) }
            }
            .keyboardShortcut("r", modifiers: .command)
            ForEach(1...9, id: \.self) { (number: Int) in
                Button("Board \(number)") { choose(number - 1) }
                    .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .command)
            }
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func choose(_ index: Int) {
        guard !boards.isFocused, boards.boards.indices.contains(index) else { return }
        boards.select(boards.boards[index].id)
    }
}
