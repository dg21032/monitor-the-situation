import SwiftUI

/// The system toolbar both shells share, so controls keep their places when iPhone Duo opens.
/// On the outer display the system moves these items to its side column.
struct BoardChrome: ViewModifier {
    /// Adds "Show beside", which only means something with two panes.
    let isWide: Bool

    @Environment(BoardStore.self) private var boards
    @Environment(FeedStore.self) private var feed
    @Environment(ShellState.self) private var shell
    @Environment(\.refreshBoard) private var refreshBoard
    @State private var now: Date = .now

    init(isWide: Bool) {
        self.isWide = isWide
    }

    func body(content: Content) -> some View {
        content
            .navigationTitle(boards.selected?.name ?? "")
            .navigationSubtitle(Text(subtitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { items }
            .task { await tick() }
    }

    private var subtitle: String {
        guard let id = boards.selectedID else { return "" }
        return RefreshAgeLabel.text(isRefreshing: feed.refreshing.contains(id),
                                    refreshedAt: feed.state(id).refreshedAt, now: now)
    }

    private func tick() async {
        while !Task.isCancelled {
            now = .now
            try? await Task.sleep(for: .seconds(15))
        }
    }

    @ToolbarContentBuilder private var items: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) { searchButton }
            .visibilityPriority(.high)
        ToolbarItem(placement: .topBarTrailing) { focusToggle }
        if !boards.isFocused {
            if isWide {
                ToolbarItem(placement: .topBarTrailing) { besideMenu }
            }
            ToolbarItem(placement: .topBarTrailing) { overviewButton }
                .visibilityPriority(.low)
        }
        ToolbarOverflowMenu {
            overflowButtons
        }
    }

    private var searchButton: some View {
        Button {
            shell.sheet = .command
        } label: {
            Label("Search", systemImage: "magnifyingglass")
        }
        .accessibilityIdentifier("toolbar.search")
    }

    private var focusToggle: some View {
        Toggle(isOn: focus) {
            Label("Focus", systemImage: "scope")
        }
        .accessibilityIdentifier("toolbar.focus")
    }

    private var overviewButton: some View {
        Button {
            shell.sheet = .overview
        } label: {
            Label("Overview", systemImage: "square.grid.2x2")
        }
        .accessibilityIdentifier("toolbar.overview")
    }

    @ViewBuilder private var overflowButtons: some View {
        Button("Refresh", systemImage: "arrow.clockwise") {
            if let board = boards.selected { refreshBoard(board) }
        }
        .accessibilityIdentifier("toolbar.refresh")
        Button("Edit board", systemImage: "pencil") {
            if let id = boards.selectedID { shell.sheet = .editBoard(id) }
        }
        .accessibilityIdentifier("toolbar.edit")
        Button("Alerts", systemImage: "bell") { shell.sheet = .alerts }
            .accessibilityIdentifier("toolbar.alerts")
        Button("Themes", systemImage: "paintpalette") { shell.sheet = .themes }
            .accessibilityIdentifier("toolbar.themes")
        Button("Settings", systemImage: "gearshape") { shell.sheet = .settings }
            .accessibilityIdentifier("toolbar.settings")
    }

    private var besideMenu: some View {
        Menu {
            Picker("Show beside", selection: beside) {
                Text("Brief").tag(BesideChoice.brief)
                ForEach(boards.boards.filter { $0.id != boards.selectedID }) { other in
                    Text(other.name).tag(BesideChoice.board(other.id))
                }
                Text("Nothing").tag(BesideChoice.nothing)
            }
        } label: {
            Label("Show beside", systemImage: "rectangle.split.2x1")
        }
        .accessibilityIdentifier("toolbar.beside")
    }

    private var focus: Binding<Bool> {
        Binding(get: { boards.isFocused }, set: { boards.isFocused = $0 })
    }

    private var beside: Binding<BesideChoice> {
        Binding(
            get: {
                if shell.hidesSecondary { return .nothing }
                if let other = boards.paired { return .board(other.id) }
                return .brief
            },
            set: { new in
                switch new {
                case .brief:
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
    case brief, nothing
    case board(UUID)
}
