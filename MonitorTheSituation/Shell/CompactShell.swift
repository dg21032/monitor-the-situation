import SwiftUI

/// Outer display and every other iPhone: one board at a time with a strip in thumb reach.
struct CompactShell: View {
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        VStack(spacing: 0) {
            if let board = boards.selected {
                CompactTopBar(board: board)
                Hairline()
            }
            BoardPager()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if boards.isFocused {
                ExitFocusBar()
            } else {
                BoardStrip()
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .fullScreenCover(item: detailBinding) { ref in
            ModuleFocusView(ref: ref)
                .environment(shell)
        }
    }

    private var detailBinding: Binding<ModuleRef?> {
        // Only the close button clears the detail, so it survives the cover going away on unfold.
        Binding(get: { sizeClass == .compact ? shell.detail : nil }, set: { _ in })
    }
}

extension ModuleRef: Identifiable {
    /// Constant, so previous and next swap the content without presenting a new cover.
    var id: String { "module" }
}

private struct CompactTopBar: View {
    let board: Board
    @Environment(BoardStore.self) private var boards

    var body: some View {
        HStack(spacing: Theme.gap) {
            VStack(alignment: .leading, spacing: 2) {
                Text(board.name).font(.mtsTitle).foregroundStyle(Theme.ink).lineLimit(1)
                RefreshAgeLabel(boardID: board.id)
            }
            Spacer(minLength: Theme.gap)
            if !boards.isFocused {
                Button("Focus") { boards.isFocused = true }
                    .buttonStyle(SquareButtonStyle())
            }
            BoardMenu(board: board, includesSettings: true)
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, Theme.gap)
    }
}

struct RefreshAgeLabel: View {
    let boardID: UUID
    @Environment(FeedStore.self) private var feed

    init(boardID: UUID) {
        self.boardID = boardID
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            Text(text(now: context.date))
                .font(.mtsData)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
        }
    }

    private func text(now: Date) -> String {
        if feed.refreshing.contains(boardID) { return "Updating" }
        guard let date = feed.state(boardID).refreshedAt else { return "Not updated yet" }
        let age = Fmt.age(date, now: now)
        return age == "now" ? "Updated now" : "Updated \(age) ago"
    }
}

struct BoardMenu: View {
    let board: Board
    let includesSettings: Bool
    @Environment(ShellState.self) private var shell
    @Environment(\.refreshBoard) private var refreshBoard

    init(board: Board, includesSettings: Bool = false) {
        self.board = board
        self.includesSettings = includesSettings
    }

    var body: some View {
        Menu {
            Button("Refresh", systemImage: "arrow.clockwise") { refreshBoard(board) }
            Button("Edit board", systemImage: "pencil") { shell.sheet = .editBoard(board.id) }
            if includesSettings {
                Button("Settings", systemImage: "gearshape") { shell.sheet = .settings }
            }
        } label: {
            SquareIcon(systemName: "ellipsis")
        }
        .accessibilityLabel("Board menu")
    }
}

/// An icon in the same frame as `SquareButtonStyle`, for menu labels.
struct SquareIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.mtsHeadline)
            .foregroundStyle(Theme.ink)
            .frame(width: 44, height: 44)
            .background(Theme.surface)
            .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
    }
}

struct ExitFocusBar: View {
    @Environment(BoardStore.self) private var boards

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            Button {
                boards.isFocused = false
            } label: {
                Text("Exit focus").frame(maxWidth: .infinity)
            }
            .buttonStyle(SquareButtonStyle())
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, Theme.gap)
        }
        .background(Theme.background)
    }
}
