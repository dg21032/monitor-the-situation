import AppIntents
import SwiftUI
import UIKit

struct RootView: View {
    @Environment(BoardStore.self) private var boards
    @Environment(FeedStore.self) private var feed
    @Environment(VisitStore.self) private var visits
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase

    @State private var shell = ShellState()
    @State private var refresher = RefreshLoop()
    @AppStorage("hasSeenIntro") private var hasSeenIntro = false

    var body: some View {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "widgets") { WidgetGallery() } else { main }
        #else
        main
        #endif
    }

    private var main: some View {
        content
            .onChange(of: AppRouter.shared.requestedBoardID, initial: true) { _, id in
                openRequested(id)
            }
            .onChange(of: boards.boards.map(\.name), initial: true) { _, _ in
                MonitorShortcuts.updateAppShortcutParameters()
            }
            .onOpenURL { url in
                // A widget that needs Pro.
                if url.scheme == "mts", url.host() == "pro" { shell.sheet = .pro(.widgets) }
                AppRouter.shared.handle(url)
            }
            .task { await start() }
    }

    private func start() async {
        #if DEBUG
        await applyLaunchArguments()
        if UserDefaults.standard.bool(forKey: "skipIntro") { return }
        #endif
        showIntroIfNeeded()
    }

    private func showIntroIfNeeded() {
        guard !hasSeenIntro, shell.sheet == nil, shell.detail == nil else { return }
        hasSeenIntro = true
        shell.sheet = .intro
    }

    #if DEBUG
    /// For screenshots: `-board MKT -brief YES -detail 0 -module chart -company NVDA -sheet overview
    /// -focus YES -theme fathom
    /// -away 180 -story YES -follow YES -skipIntro YES`.
    private func applyLaunchArguments() async {
        let defaults = UserDefaults.standard
        if let code = defaults.string(forKey: "board"), let board = boards.boards.first(where: { $0.code == code }) {
            boards.select(board.id)
        }
        if defaults.bool(forKey: "brief") || defaults.bool(forKey: "stream"), let id = boards.selectedID {
            shell.briefBoards.insert(id)
        }
        applyDetailArguments(defaults)
        if defaults.bool(forKey: "focus") { boards.isFocused = true }
        if let palette = ThemePalette(rawValue: defaults.string(forKey: "theme") ?? "") {
            ThemeSettings.shared.choices.palette = palette
        }
        if let name = defaults.string(forKey: "sheet"), let sheet = Self.sheet(named: name) { shell.sheet = sheet }
        if let symbol = defaults.string(forKey: "company") { shell.sheet = .company(symbol: symbol) }
        if let minutes = Int(defaults.string(forKey: "away") ?? ""), let id = boards.selectedID {
            visits.backdate(id, minutes: minutes)
        }
        if defaults.bool(forKey: "article") { await openTopArticle() }
        if defaults.bool(forKey: "story") { await openTopStory(follow: false) }
        if defaults.bool(forKey: "follow") { await openTopStory(follow: true) }
    }

    private func applyDetailArguments(_ defaults: UserDefaults) {
        guard let board = boards.selected else { return }
        if let number = Int(defaults.string(forKey: "detail") ?? ""), board.modules.indices.contains(number) {
            shell.detail = ModuleRef(boardID: board.id, moduleID: board.modules[number].id)
        }
        if let kind = ModuleKind(rawValue: defaults.string(forKey: "module") ?? ""),
           let module = board.modules.first(where: { $0.kind == kind }) {
            shell.detail = ModuleRef(boardID: board.id, moduleID: module.id)
        }
    }

    private static func sheet(named name: String) -> ShellSheet? {
        switch name {
        case "overview": .overview
        case "command": .command
        case "alerts": .alerts
        case "themes": .themes
        case "settings": .settings
        case "newBoard": .newBoard
        case "pro": .pro(.boards)
        default: nil
        }
    }

    /// Opens the newest article with a direct link.
    private func openTopArticle() async {
        for _ in 0..<60 {
            if let board = boards.selected, let item = feed.state(board.id).items.first(where: { (item: SignalItem) -> Bool in
                guard item.kind == .article, let url = item.url else { return false }
                return !ArticleClient.isRedirect(url)
            }) {
                shell.sheet = .article(item)
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { return }
        }
    }

    /// Waits up to 30 seconds for the top development to have a thread.
    private func openTopStory(follow: Bool) async {
        for _ in 0..<60 {
            if let board = boards.selected, let top = feed.latestReport(board.id)?.developments.first,
               feed.thread(top.id, on: board.id) != nil {
                shell.sheet = follow ? .followStory(boardID: board.id, storyID: top.id) : .story(boardID: board.id, storyID: top.id)
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { return }
        }
    }
    #endif

    private var content: some View {
        layout
            .background { KeyboardCommands() }
            .background(Theme.background.ignoresSafeArea())
            .environment(shell)
            .environment(\.refreshBoard, RefreshBoardAction { board in
                refresher.refresh(board, feed: feed, force: true)
            })
            .sheet(item: sheetBinding) { sheet in
                ShellSheetContent(sheet: sheet)
                    .environment(shell)
            }
            .sensoryFeedback(.selection, trigger: boards.selectedID)
            .sensoryFeedback(.impact(weight: .light), trigger: boards.isFocused)
            .onChange(of: scenePhase, initial: true) { _, phase in
                handlePhase(phase)
            }
            .onChange(of: boards.isFocused && scenePhase == .active, initial: true) { _, keepAwake in
                UIApplication.shared.isIdleTimerDisabled = keepAwake
            }
            .onChange(of: boards.selectedID) { old, new in
                moveVisit(from: old, to: new)
                selectionChanged()
            }
            .onChange(of: boards.isFocused) { _, isFocused in
                // A module opened from the board beside must not stay up in focus.
                if isFocused, shell.detail?.boardID != boards.selectedID { shell.detail = nil }
            }
            .onChange(of: boards.pairedID) { _, _ in
                if let board = boards.paired { refresher.refresh(board, feed: feed) }
            }
            .onChange(of: RefreshSignature(boards.selected)) { old, new in
                // Fetch for edited modules at once instead of waiting out the interval.
                if old.boardID == new.boardID, let board = boards.selected {
                    refresher.refresh(board, feed: feed, force: true)
                }
            }
    }

    @ViewBuilder private var layout: some View {
        if sizeClass == .regular {
            DuoShell()
        } else {
            CompactShell()
        }
    }

    /// On a compact display an open module covers the root, so its cover presents the sheets.
    private var coverHostsSheets: Bool { sizeClass != .regular && shell.detail != nil }

    private var sheetBinding: Binding<ShellSheet?> {
        Binding(
            get: { coverHostsSheets ? nil : shell.sheet },
            set: { new in
                if new == nil && coverHostsSheets { return }
                shell.sheet = new
            }
        )
    }

    private func handlePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            refresher.start(boards: boards, feed: feed)
            if let id = boards.selectedID { visits.arrive(id) }
        case .background:
            leaveVisit(boards.selectedID)
            refresher.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        default:
            break
        }
    }

    private func moveVisit(from old: UUID?, to new: UUID?) {
        // In the background the visit has already ended. The next activation arrives.
        guard scenePhase != .background else { return }
        leaveVisit(old)
        if let new { visits.arrive(new) }
    }

    /// Only a board that was being looked at gets a new mark.
    private func leaveVisit(_ id: UUID?) {
        guard let board = boards.board(id), visits.isVisiting(board.id) else { return }
        visits.leave(board.id, prices: feed.prices(for: board))
    }

    private func selectionChanged() {
        if let detail = shell.detail, detail.boardID != boards.selectedID, detail.boardID != boards.pairedID {
            shell.detail = nil
        }
        if let board = boards.selected { refresher.refresh(board, feed: feed) }
    }

    private func openRequested(_ id: UUID?) {
        guard let id else { return }
        AppRouter.shared.requestedBoardID = nil
        guard boards.board(id) != nil else { return }
        if boards.selectedID != id { boards.isFocused = false }
        shell.sheet = nil
        shell.detail = nil
        boards.select(id)
    }
}

/// Every sheet, for whichever view is able to present it.
struct ShellSheetContent: View {
    let sheet: ShellSheet
    @Environment(BoardStore.self) private var boards

    var body: some View {
        switch sheet {
        case .overview:
            OverviewView()
        case .newBoard:
            NewBoardView()
        case .settings:
            SettingsView()
        case .command:
            CommandBarView()
        case .alerts:
            AlertsView()
        case .themes:
            ThemeSettingsView()
        case .intro:
            IntroView()
        case .company(let symbol):
            CompanyView(symbol: symbol)
        case .article(let item):
            ArticleView(item: item)
        case .editBoard(let id):
            if let board = boards.board(id) {
                BoardEditorView(board: board)
            }
        case .story(let boardID, let storyID):
            StoryFileView(boardID: boardID, storyID: storyID)
        case .followStory(let boardID, let storyID):
            FollowStoryView(boardID: boardID, storyID: storyID)
        case .pro(let feature):
            ProView(reason: feature)
        }
    }
}

/// The parts of a board that change what it fetches. Notes are left out so typing does not refetch.
private struct RefreshSignature: Equatable {
    var boardID: UUID?
    var parts: [String]

    init(_ board: Board?) {
        boardID = board?.id
        var result: [String] = board?.mutedTerms ?? []
        for module in board?.modules ?? [] {
            let config = module.config
            result.append(module.id.uuidString)
            result.append(config.query)
            result.append(config.range.rawValue)
            result.append(config.symbols.joined(separator: ","))
            result.append(config.sourceIDs.joined(separator: ","))
        }
        parts = result
    }
}

/// Lets any screen ask for an immediate refresh that is cancelled along with the loop.
struct RefreshBoardAction {
    var run: @MainActor (Board) -> Void = { _ in }
    @MainActor func callAsFunction(_ board: Board) { run(board) }
}

extension EnvironmentValues {
    @Entry var refreshBoard = RefreshBoardAction()
}
