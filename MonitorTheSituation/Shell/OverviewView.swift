import SwiftUI

/// Every board at once.
struct OverviewView: View {
    @Environment(BoardStore.self) private var boards
    @Environment(FeedStore.self) private var feed
    @Environment(ShellState.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var pendingDelete: Board? = nil

    var body: some View {
        NavigationStack {
            List {
                ForEach(boards.boards) { board in
                    row(board)
                }
                .onMove { offsets, destination in
                    boards.move(from: offsets, to: destination)
                }
                .onDelete { offsets in
                    if let index = offsets.first, boards.boards.indices.contains(index) {
                        pendingDelete = boards.boards[index]
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Overview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Delete board?", isPresented: isConfirmingDelete, presenting: pendingDelete) { board in
                Button("Delete", role: .destructive) { delete(board.id) }
                Button("Cancel", role: .cancel) {}
            } message: { board in
                Text("\(board.name) and its modules will be removed.")
            }
        }
    }

    private func delete(_ id: UUID) {
        boards.delete(id)
        // The last board cannot be deleted, so keep its data if it is still there.
        if boards.board(id) == nil { feed.forget(id) }
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private func row(_ board: Board) -> some View {
        Button {
            boards.select(board.id)
            dismiss()
        } label: {
            OverviewCard(board: board, isSelected: board.id == boards.selectedID)
        }
        .buttonStyle(.plain)
        .listRowBackground(Theme.background)
        .listRowSeparator(.hidden)
        .deleteDisabled(boards.boards.count <= 1)
        .contextMenu {
            Button("Edit board", systemImage: "pencil") { shell.sheet = .editBoard(board.id) }
            if boards.boards.count > 1 {
                Button("Delete board", systemImage: "trash", role: .destructive) { pendingDelete = board }
            }
        }
    }
}

private struct OverviewCard: View {
    let board: Board
    let isSelected: Bool
    @Environment(FeedStore.self) private var feed

    var body: some View {
        let state = feed.state(board.id)
        let report = state.reports.first
        VStack(alignment: .leading, spacing: 6) {
            titleRow
            HStack(spacing: Theme.gap) {
                Text(board.kind.label).font(.mtsCaption).foregroundStyle(Theme.muted)
                Text("\(report?.newItemCount ?? 0) new").font(.mtsData).foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
                RefreshAgeLabel(boardID: board.id)
            }
            Text(state.items.first?.title ?? "No headlines yet. Open the board to load it.")
                .font(.mtsBody)
                .foregroundStyle(state.items.isEmpty ? Theme.muted : Theme.ink)
                .lineLimit(2)
            if let top = report?.developments.max(by: { $0.score < $1.score }) {
                Hairline()
                HStack(alignment: .top, spacing: Theme.gap) {
                    StatusTag(status: top.status)
                    Text(top.title).font(.mtsCaption).foregroundStyle(Theme.ink).lineLimit(2)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface)
        .overlay(Rectangle().strokeBorder(isSelected ? Theme.accentMark : Theme.line, lineWidth: 1))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var titleRow: some View {
        HStack(spacing: Theme.gap) {
            Text(board.code).font(.mtsData).foregroundStyle(Theme.muted)
            Text(board.name).font(.mtsHeadline).foregroundStyle(Theme.ink).lineLimit(1)
            Spacer(minLength: 0)
            if feed.hasUnread(board.id) {
                Rectangle().fill(Theme.accentMark).frame(width: 6, height: 6)
                    .accessibilityLabel("Unread analysis")
            }
        }
    }
}
