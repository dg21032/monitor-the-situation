import SwiftUI

struct NotesTile: View {
    private let module: Module

    init(module: Module) {
        self.module = module
    }

    var body: some View {
        if module.config.note.isEmpty {
            TileMessage(text: "Tap to write a note.")
        } else {
            Text(module.config.note)
                .font(.mtsBody)
                .foregroundStyle(Theme.ink)
                .padding(10)
        }
    }
}

struct NotesDetail: View {
    private let module: Module
    private let board: Board
    @Environment(BoardStore.self) private var boards

    @State private var text: String
    /// The note as this editor last saw it in the store.
    @State private var synced: String

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
        _text = State(initialValue: module.config.note)
        _synced = State(initialValue: module.config.note)
    }

    private var storedNote: String { boards.currentModule(module, on: board).config.note }

    var body: some View {
        TextEditor(text: $text)
            .font(.mtsBody)
            .foregroundStyle(Theme.ink)
            .scrollContentBackground(.hidden)
            .padding(Theme.gap)
            .background(Theme.surface)
            .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
            .padding(Theme.gutter)
            .accessibilityLabel("Note")
            .task(id: text) {
                do {
                    try await Task.sleep(for: .milliseconds(500))
                } catch {
                    return
                }
                save()
            }
            .onChange(of: storedNote, initial: true) { _, newValue in
                if text == synced { text = newValue }
                synced = newValue
            }
            .onDisappear { save() }
    }

    private func save() {
        guard text != synced else { return }
        var current = boards.currentModule(module, on: board)
        current.config.note = text
        synced = text
        boards.updateModule(current, on: board.id)
    }
}
