import SwiftUI

/// Outer display and every other iPhone: one board at a time with a strip in thumb reach.
struct CompactShell: View {
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        NavigationStack {
            BoardPager()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomBar
                }
                .background(Theme.background.ignoresSafeArea())
                .modifier(BoardChrome(isWide: false))
        }
        .fullScreenCover(item: detailBinding) { ref in
            cover(ref)
        }
    }

    @ViewBuilder private var bottomBar: some View {
        if boards.isFocused {
            ExitFocusBar()
        } else {
            BoardStrip()
        }
    }

    /// The cover hosts sheets opened from a module, since the root cannot present over it.
    private func cover(_ ref: ModuleRef) -> some View {
        ModuleFocusView(ref: ref)
            .environment(shell)
            .sheet(item: sheetBinding) { sheet in
                ShellSheetContent(sheet: sheet)
                    .environment(shell)
            }
    }

    private var sheetBinding: Binding<ShellSheet?> {
        Binding(get: { shell.sheet }, set: { shell.sheet = $0 })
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

struct RefreshAgeLabel: View {
    let boardID: UUID
    @Environment(FeedStore.self) private var feed

    init(boardID: UUID) {
        self.boardID = boardID
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            Text(Self.text(isRefreshing: feed.refreshing.contains(boardID),
                           refreshedAt: feed.state(boardID).refreshedAt, now: context.date))
                .font(.mtsData)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
        }
    }

    static func text(isRefreshing: Bool, refreshedAt: Date?, now: Date) -> String {
        if isRefreshing { return "Updating" }
        guard let refreshedAt else { return "Not updated yet" }
        let age = Fmt.age(refreshedAt, now: now)
        return age == "now" ? "Updated now" : "Updated \(age) ago"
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
            .accessibilityIdentifier("focus.exit")
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, Theme.gap)
        }
        .background(Theme.background)
    }
}
