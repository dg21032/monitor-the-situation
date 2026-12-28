import SwiftUI

struct SitRepCard: View {
    let report: SitRep
    let board: Board
    var isExpanded: Bool

    @Environment(FeedStore.self) private var feed
    @Environment(ShellState.self) private var shell
    @State private var openID: String? = nil

    init(report: SitRep, board: Board, isExpanded: Bool) {
        self.report = report
        self.board = board
        self.isExpanded = isExpanded
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if isExpanded {
                expanded
            } else {
                collapsed
            }
        }
        .padding(Theme.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.raised)
        .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(report.headline)
                .font(.mtsTitle)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("\(Fmt.clock(report.createdAt)), \(report.newItemCount) new \(report.newItemCount == 1 ? "item" : "items")")
                .font(.mtsData)
                .foregroundStyle(Theme.muted)
        }
    }

    private var collapsed: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(report.developments.prefix(3))) { development in
                VStack(alignment: .leading, spacing: 3) {
                    StatusTag(status: development.status)
                    Text(development.title).font(.mtsBody).foregroundStyle(Theme.ink).lineLimit(2)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(report.assessment).font(.mtsBody).foregroundStyle(Theme.ink)
            developmentList
            notes("Markets", report.marketNotes)
            notes("Watch next", report.watchNext)
            Text(report.origin == .model ? "Written on device by the model" : "Written by rules")
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
        }
    }

    private var developmentList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(report.developments) { development in
                Hairline()
                developmentButton(development)
                if openID == development.id {
                    storyButton(development)
                    sources(development)
                }
            }
        }
    }

    @ViewBuilder private func storyButton(_ development: Development) -> some View {
        if feed.thread(development.id, on: board.id) != nil {
            Button("Open story file") {
                shell.sheet = .story(boardID: board.id, storyID: development.id)
            }
            .buttonStyle(SquareButtonStyle())
            .padding(.bottom, Theme.gap)
        }
    }

    private func outlets(_ names: [String]) -> String {
        names.count > 4 ? names.prefix(3).joined(separator: ", ") + " and \(names.count - 3) more" : names.joined(separator: ", ")
    }

    private func developmentButton(_ development: Development) -> some View {
        Button {
            openID = openID == development.id ? nil : development.id
        } label: {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    StatusTag(status: development.status)
                    Text(development.title)
                        .font(.mtsHeadline)
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                    Text("Score \(development.score). \(outlets(development.sourceNames))")
                        .font(.mtsCaption)
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: openID == development.id ? "minus" : "plus")
                    .font(.mtsCaption)
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(openID == development.id ? "Expanded" : "Collapsed")
        .accessibilityHint("Shows the source articles")
    }

    @ViewBuilder private func sources(_ development: Development) -> some View {
        let wanted = Set(development.itemIDs)
        let items = feed.state(board.id).items.filter { wanted.contains($0.id) }
        VStack(alignment: .leading, spacing: 0) {
            if items.isEmpty {
                Text("The source articles are no longer stored.")
                    .font(.mtsCaption)
                    .foregroundStyle(Theme.muted)
                    .padding(10)
            }
            ForEach(items) { item in
                TileHeadlineRow(item: item)
                Hairline()
            }
        }
        .background(Theme.surface)
    }

    @ViewBuilder private func notes(_ title: String, _ lines: [String]) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.mtsHeadline).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(lines.enumerated()), id: \.offset) { entry in
                    Text(entry.element).font(.mtsBody).foregroundStyle(Theme.ink)
                }
            }
        }
    }
}

struct SitRepSummaryBar: View {
    let report: SitRep?
    var onOpen: () -> Void

    init(report: SitRep?, onOpen: @escaping () -> Void) {
        self.report = report
        self.onOpen = onOpen
    }

    var body: some View {
        Button {
            onOpen()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(report?.headline ?? "No report yet. Refresh the board to file one.")
                    .font(.mtsHeadline)
                    .foregroundStyle(report == nil ? Theme.muted : Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if let report {
                    Text(Fmt.age(report.createdAt))
                        .font(.mtsData)
                        .foregroundStyle(Theme.muted)
                        .fixedSize()
                }
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Theme.raised)
            .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the stream")
    }
}
