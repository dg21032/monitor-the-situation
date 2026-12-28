import SwiftUI

/// One module on its own, with previous and next within its board.
struct ModuleFocusView: View {
    let ref: ModuleRef
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell

    init(ref: ModuleRef) {
        self.ref = ref
    }

    var body: some View {
        // Read the live ref so previous and next update a presented cover.
        let current = shell.detail ?? ref
        VStack(spacing: 0) {
            if let board = boards.board(current.boardID),
               let module = board.modules.first(where: { $0.id == current.moduleID }) {
                header(board: board, module: module)
                Hairline()
                ModuleDetailView(module: module, board: board)
                    .id(module.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                TileMessage(text: "This module was removed.", actionTitle: "Close") {
                    shell.detail = nil
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }

    private func header(board: Board, module: Module) -> some View {
        let ordered = GridPacker.ordered(board.modules)
        let index = ordered.firstIndex { $0.id == module.id } ?? 0
        return HStack(spacing: Theme.gap) {
            Button { shell.detail = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(SquareButtonStyle())
                .accessibilityLabel("Close module")
                .accessibilityIdentifier("module.close")
                .keyboardShortcut(.cancelAction)
            Text(module.title).font(.mtsTitle).foregroundStyle(Theme.ink).lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            stepButton("chevron.left", label: "Previous module", target: index - 1, in: ordered, board: board)
            stepButton("chevron.right", label: "Next module", target: index + 1, in: ordered, board: board)
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, Theme.gap)
    }

    private func stepButton(_ symbol: String, label: String, target: Int, in ordered: [Module], board: Board) -> some View {
        Button {
            if ordered.indices.contains(target) {
                shell.detail = ModuleRef(boardID: board.id, moduleID: ordered[target].id)
            }
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(SquareButtonStyle())
        .disabled(!ordered.indices.contains(target))
        .opacity(ordered.indices.contains(target) ? 1 : 0.4)
        .accessibilityLabel(label)
    }
}
