import SwiftUI

/// Splits one story off into its own board.
struct FollowStoryView: View {
    let boardID: UUID
    let storyID: String

    @Environment(BoardStore.self) private var boards
    @Environment(FeedStore.self) private var feed
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var search = ""
    @State private var subject = ""
    @State private var isFilled = false
    @State private var wanted: ProFeature?

    init(boardID: UUID, storyID: String) {
        self.boardID = boardID
        self.storyID = storyID
    }

    private var canCreate: Bool {
        !trimmed(name).isEmpty && !trimmed(search).isEmpty && !trimmed(subject).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                if feed.thread(storyID, on: boardID) == nil {
                    Text("This story is no longer on file. Close this and open a newer report.")
                        .foregroundStyle(Theme.muted)
                } else {
                    fields
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Follow this story")
            .proSheet($wanted)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear { fill() }
        }
    }

    @ViewBuilder private var fields: some View {
        Section("Name") {
            TextField("Board name", text: $name)
        }
        .textCase(nil)
        Section {
            TextField("News search", text: $search)
        } header: {
            Text("News search")
        } footer: {
            Text("Finds headlines for the situation tracker.")
        }
        .textCase(nil)
        Section {
            TextField("Subject", text: $subject)
        } header: {
            Text("Subject")
        } footer: {
            Text("Used for coverage volume, media and tracked terms. Keep it short, because it must match closely.")
        }
        .textCase(nil)
        Section {
            Button("Create") { create() }
                .disabled(!canCreate)
        }
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func fill() {
        guard !isFilled, let thread = feed.thread(storyID, on: boardID) else { return }
        isFilled = true
        let aliases = Set(thread.aliases)
        let developments: [Development] = feed.state(boardID).reports.flatMap(\.developments)
        let title = developments.first { aliases.contains($0.id) }?.title ?? thread.titles.last?.text ?? ""
        let headlines: [String] = thread.outlets.map { headline($0) }
        let query = StoryQuery.suggest(title: title, titles: headlines)
        name = query.subject
        search = query.search
        subject = query.subject
    }

    /// Drops the outlet name that some feeds add to the end of a title.
    private func headline(_ outlet: StoryOutlet) -> String {
        var title = outlet.title
        for separator in [" - ", " | "] {
            let suffix = separator + outlet.name
            if title.hasSuffix(suffix) { title = String(title.dropLast(suffix.count)) }
        }
        return title
    }

    private func create() {
        guard canCreate else { return }
        guard ProStore.shared.plan.canAddBoard(having: boards.boards.count) else { wanted = .boards; return }
        let day = Date.now.formatted(.dateTime.day().month(.abbreviated))
        let source = boards.board(boardID)?.name ?? "another board"
        let query = StoryQuery(search: trimmed(search), subject: trimmed(subject))
        let board = BoardTemplates.following(name: trimmed(name), query: query, note: "Split from \(source) on \(day).")
        boards.isFocused = false
        boards.add(board)
        dismiss()
    }
}
