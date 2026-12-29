import SwiftUI

private struct CommandExample: Identifiable {
    let text: String
    let detail: String
    var id: String { text }
}

/// Type a board, a symbol or a command. Return runs the first suggestion.
struct CommandBarView: View {
    @Environment(BoardStore.self) private var boards
    @Environment(FeedStore.self) private var feed
    @Environment(LibraryStore.self) private var library
    @Environment(DeskStore.self) private var desk
    @Environment(ShellState.self) private var shell
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var matches: [SymbolMatch] = []
    @State private var matchedQuery = ""
    @State private var recents: [String] = UserDefaults.standard.stringArray(forKey: "recentCommands") ?? []
    /// Runs once the sheet has gone, so it does not present over a sheet that is still closing.
    @State private var pending: CommandAction? = nil
    @FocusState private var isTyping: Bool

    private var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                field
                Hairline()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if query.isEmpty {
                            startRows
                        } else {
                            suggestionRows
                        }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(Theme.background)
            .navigationTitle("Command")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .onAppear { isTyping = true }
        .onDisappear { performPending() }
        .task(id: query) { await searchSymbols() }
    }

    private var field: some View {
        TextField("Board, symbol or command", text: $text)
            .font(.mtsTitle)
            .foregroundStyle(Theme.ink)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.go)
            .focused($isTyping)
            .onSubmit { runFirst() }
            .padding(.horizontal, Theme.gutter)
            .frame(minHeight: 52)
            .background(Theme.surface)
            .accessibilityLabel("Command")
    }

    // MARK: Rows

    @ViewBuilder private var startRows: some View {
        if !recents.isEmpty {
            heading("Recent")
            ForEach(recents, id: \.self) { recent in
                fillRow(recent, detail: "Type it again", symbolName: "clock.arrow.circlepath")
            }
        }
        heading("Try")
        ForEach(examples) { example in
            fillRow(example.text, detail: example.detail, symbolName: "text.cursor")
        }
    }

    private var suggestionRows: some View {
        ForEach(suggestions) { suggestion in
            row(suggestion.title, detail: suggestion.detail, symbolName: suggestion.symbolName) {
                run(suggestion)
            }
        }
    }

    private var examples: [CommandExample] {
        var result = [CommandExample(text: "NVDA filings", detail: "Open a company"),
                      CommandExample(text: "NVDA vs AMD", detail: "Compare prices")]
        if let code = boards.boards.first?.code {
            result.append(CommandExample(text: "focus \(code)", detail: "Hold one board"))
        }
        result.append(CommandExample(text: "follow Red Sea shipping", detail: "Start a board for a situation"))
        result.append(CommandExample(text: "calendar", detail: "Data releases and Fed dates"))
        return result
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.mtsCaption)
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, Theme.gutter)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func fillRow(_ title: String, detail: String, symbolName: String) -> some View {
        row(title, detail: detail, symbolName: symbolName) {
            text = title
            isTyping = true
        }
    }

    private func row(_ title: String, detail: String, symbolName: String,
                     action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 12) {
                    Image(systemName: symbolName)
                        .foregroundStyle(Theme.muted)
                        .frame(minWidth: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.mtsHeadline).foregroundStyle(Theme.ink)
                        Text(detail).font(.mtsCaption).foregroundStyle(Theme.muted)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Hairline()
        }
    }

    // MARK: Suggestions

    /// Parsed suggestions, then live symbol matches, with "Follow" kept last.
    private var suggestions: [CommandSuggestion] {
        var result = parsed
        var follow: CommandSuggestion?
        if let last = result.last, case .follow = last.action {
            follow = result.removeLast()
        }
        if matchedQuery == query {
            let listed = Set(result.map(\.id))
            result += matches.prefix(5).map { suggestion(for: $0) }.filter { !listed.contains($0.id) }
        }
        if let follow { result.append(follow) }
        return result
    }

    private var parsed: [CommandSuggestion] {
        let holdings = library.positions.map(\.symbol)
        let names = feed.quotes.mapValues(\.name)
        let symbols = CommandParser.knownSymbols(boards: boards.boards, holdings: holdings, names: names)
        return CommandParser.suggestions(for: query, boards: boards.boards, currentBoardID: boards.selectedID,
                                         symbols: symbols, stories: stories)
    }

    /// The last day's stories. Focus keeps other boards' activity out.
    private var stories: [CommandStory] {
        let since = Date.now.addingTimeInterval(-86_400)
        let shown = boards.isFocused ? boards.boards.filter { $0.id == boards.selectedID } : boards.boards
        var result: [CommandStory] = []
        for board in shown {
            let developments = feed.latestReport(board.id)?.developments ?? []
            for development in developments where development.latestAt > since {
                result.append(CommandStory(boardID: board.id, storyID: development.id, title: development.title))
            }
        }
        return result
    }

    private func suggestion(for match: SymbolMatch) -> CommandSuggestion {
        let detail = [match.name, match.exchange].filter { !$0.isEmpty }.joined(separator: ", ")
        return CommandSuggestion(id: "company:\(match.symbol)", title: match.symbol, detail: detail,
                                 symbolName: "magnifyingglass", action: .company(match.symbol))
    }

    private func searchSymbols() async {
        let wanted = query
        guard !wanted.isEmpty, !wanted.lowercased().hasPrefix("follow ") else { return }
        do {
            try await Task.sleep(for: .milliseconds(250))
            let result = try await desk.search(wanted)
            if Task.isCancelled { return }
            matches = result
            matchedQuery = wanted
        } catch {
            return
        }
    }

    // MARK: Running

    private func runFirst() {
        guard !query.isEmpty, let first = suggestions.first else { return }
        run(first)
    }

    private func run(_ suggestion: CommandSuggestion) {
        remember(query)
        switch suggestion.action {
        case .sheet(let sheet):
            shell.sheet = sheet
        case .company(let symbol):
            shell.sheet = .company(symbol: symbol)
        case .story(let boardID, let storyID):
            shell.sheet = .story(boardID: boardID, storyID: storyID)
        default:
            pending = suggestion.action
            dismiss()
        }
    }

    private func remember(_ command: String) {
        guard !command.isEmpty else { return }
        let others = recents.filter { $0.caseInsensitiveCompare(command) != .orderedSame }
        recents = Array(([command] + others).prefix(8))
        UserDefaults.standard.set(recents, forKey: "recentCommands")
    }

    private func performPending() {
        guard let action = pending else { return }
        pending = nil
        switch action {
        case .openBoard(let id):
            show(id)
        case .focusBoard(let id):
            show(id)
            boards.isFocused = true
        case .brief(let id):
            show(id)
            shell.briefBoards.insert(id)
            shell.hidesSecondary = false
            boards.pairedID = nil
        case .openModule(let boardID, let moduleID):
            show(boardID)
            shell.detail = ModuleRef(boardID: boardID, moduleID: moduleID)
        case .addModule(let kind):
            addModule(kind)
        case .follow(let topic):
            guard ProStore.shared.plan.canAddBoard(having: boards.boards.count) else {
                shell.sheet = .pro(.boards)
                return
            }
            boards.isFocused = false
            shell.detail = nil
            boards.add(BoardTemplates.evolving(name: topic, query: topic))
        case .addToWatchlist(let symbol, let boardID):
            addToWatchlist(symbol, boardID)
        case .compare(let symbols):
            compare(symbols)
        case .sheet, .company, .story:
            break
        }
    }

    private func show(_ id: UUID) {
        if boards.selectedID != id { boards.isFocused = false }
        shell.detail = nil
        boards.select(id)
    }

    private func addModule(_ kind: ModuleKind) {
        guard var board = boards.selected else { return }
        let module = Module(title: kind.label, kind: kind, span: kind == .world ? .tall : .wide)
        board.modules.append(module)
        boards.update(board)
        shell.detail = ModuleRef(boardID: board.id, moduleID: module.id)
    }

    private func addToWatchlist(_ symbol: String, _ boardID: UUID) {
        guard var board = boards.board(boardID) else { return }
        if let index = board.modules.firstIndex(where: { $0.kind == .watchlist }) {
            if !board.modules[index].config.symbols.contains(symbol) {
                board.modules[index].config.symbols.append(symbol)
            }
        } else {
            board.modules.append(Module(title: "Watchlist", kind: .watchlist, config: ModuleConfig(symbols: [symbol])))
        }
        boards.update(board)
        show(boardID)
        let store = feed
        Task { await store.loadPrices([symbol]) }
    }

    /// Reuses the board's compare module when it has one.
    private func compare(_ symbols: [String]) {
        guard var board = boards.selected else { return }
        let moduleID: UUID
        if let index = board.modules.firstIndex(where: { $0.kind == .compare }) {
            board.modules[index].config.symbols = symbols
            moduleID = board.modules[index].id
        } else {
            let module = Module(title: "Compare", kind: .compare,
                                config: ModuleConfig(symbols: symbols, range: .month))
            board.modules.append(module)
            moduleID = module.id
        }
        boards.update(board)
        shell.detail = ModuleRef(boardID: board.id, moduleID: moduleID)
    }
}
