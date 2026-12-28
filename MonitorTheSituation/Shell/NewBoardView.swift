import SwiftUI

struct NewBoardView: View {
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var topic = ""

    private var trimmedTopic: String { topic.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Topic, for example Red Sea shipping", text: $topic)
                        .submitLabel(.done)
                        .onSubmit { follow() }
                    Button("Create board") { follow() }
                        .disabled(trimmedTopic.isEmpty)
                } header: {
                    Text("Follow a situation")
                } footer: {
                    Text("Tracks one story across outlets as it develops.")
                }
                .textCase(nil)
                Section("Start from") {
                    Button("Favorites") { add(BoardTemplates.favorites()) }
                    Button("Markets") { add(BoardTemplates.markets()) }
                    Button("Natural hazards") { add(BoardTemplates.hazards()) }
                    Button("Empty") { addEmpty() }
                }
                .textCase(nil)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("New board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func follow() {
        guard !trimmedTopic.isEmpty else { return }
        add(BoardTemplates.evolving(name: trimmedTopic, query: trimmedTopic))
    }

    private func add(_ board: Board) {
        boards.add(board)
        dismiss()
    }

    private func addEmpty() {
        let board = Board(name: "New board", code: "NEW", symbol: "square.grid.2x2", kind: .standing, modules: [])
        boards.add(board)
        // Swaps this sheet for the editor.
        shell.sheet = .editBoard(board.id)
    }
}
