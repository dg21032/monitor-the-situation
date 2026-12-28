import SwiftUI

extension EnvironmentValues {
    /// True while the board under the card is moving, so the card holds its height.
    @Entry var isBoardScrolling = false
}

/// What changed since the user last looked at this board.
struct CatchUpCard: View {
    let board: Board

    @Environment(VisitStore.self) private var visits
    @Environment(FeedStore.self) private var feed
    @Environment(ShellState.self) private var shell
    @Environment(\.isBoardScrolling) private var isBoardScrolling
    /// What was showing when scrolling began.
    @State private var held: CatchUp? = nil

    init(board: Board) {
        self.board = board
    }

    var body: some View {
        if let mark = visits.anchors[board.id] {
            card(held ?? catchUp(mark))
                .onChange(of: isBoardScrolling) { _, isScrolling in
                    held = isScrolling ? catchUp(mark) : nil
                }
        }
    }

    private func catchUp(_ mark: VisitMark) -> CatchUp {
        CatchUpBuilder.make(mark: mark, latest: feed.latestReport(board.id), threads: feed.threads[board.id] ?? [],
                            prices: feed.prices(for: board), refreshedAt: feed.state(board.id).refreshedAt)
    }

    private func card(_ summary: CatchUp) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(summary.since)
            Hairline()
            if let text = message(summary) {
                Text(text)
                    .font(.mtsBody)
                    .foregroundStyle(Theme.muted)
                    .padding(10)
            }
            ForEach(summary.stories) { story in
                storyRow(story)
            }
            ForEach(summary.moves) { move in
                moveRow(move)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface)
        .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
    }

    private func header(_ since: Date) -> some View {
        HStack(spacing: Theme.gap) {
            Text("Since you last looked").font(.mtsHeadline).foregroundStyle(Theme.ink)
            Text(time(since)).font(.mtsData).foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            Button {
                visits.dismiss(board.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.mtsHeadline)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss changes")
        }
        .padding(.leading, 10)
    }

    private func message(_ summary: CatchUp) -> String? {
        if !summary.isChecked {
            let hasFailed = board.modules.contains { feed.moduleErrors[$0.id] != nil }
            return hasFailed && !feed.refreshing.contains(board.id) ? "Could not check for changes" : "Checking for changes"
        }
        if summary.stories.isEmpty && summary.moves.isEmpty {
            return "Nothing new since \(time(summary.since))"
        }
        return nil
    }

    private func storyRow(_ story: CatchUp.Story) -> some View {
        Button {
            shell.sheet = .story(boardID: board.id, storyID: story.id)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(story.title)
                    .font(.mtsBody)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Text(words(story.change)).font(.mtsCaption).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func moveRow(_ move: CatchUp.Move) -> some View {
        HStack(spacing: Theme.gap) {
            Text(move.symbol).font(.mtsData).foregroundStyle(Theme.ink)
            Spacer(minLength: Theme.gap)
            Text(Fmt.percent(move.percent)).font(.mtsFigure).foregroundStyle(Theme.change(move.percent))
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
    }

    private func words(_ change: CatchUp.Change) -> String {
        switch change {
        case .new: return "New"
        case .rose: return "Now a top story"
        case .grew(let from, let to): return "\(from) to \(to) outlets"
        case .quieter: return "Going quiet"
        }
    }

    /// The day is added once the time alone would be ambiguous.
    private func time(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return Fmt.clock(date) }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
