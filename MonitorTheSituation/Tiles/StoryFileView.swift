import Charts
import SwiftUI

/// Everything on file about one story: when it was first seen, how coverage grew and who carried it.
struct StoryFileView: View {
    let boardID: UUID
    let storyID: String

    @Environment(FeedStore.self) private var feed
    @Environment(ShellState.self) private var shell
    @Environment(\.dismiss) private var dismiss

    init(boardID: UUID, storyID: String) {
        self.boardID = boardID
        self.storyID = storyID
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let thread = feed.thread(storyID, on: boardID) {
                    file(thread)
                } else {
                    TileMessage(text: "This story is no longer on file. Close this and open a newer report.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(Theme.background)
            .navigationTitle("Story file")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func file(_ thread: StoryThread) -> some View {
        VStack(alignment: .leading, spacing: Theme.gutter) {
            header(thread)
            if thread.points.count > 1 {
                section("Outlets over time") {
                    StoryChart(points: thread.points, lastSeenAt: thread.lastSeenAt)
                }
            }
            outletList(thread.outlets)
            if thread.titles.count > 1 {
                titleList(thread.titles)
            }
            // Side by side, or stacked when large text needs the room.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.gap) { actions(thread) }
                VStack(alignment: .leading, spacing: Theme.gap) { actions(thread) }
            }
        }
        .padding(Theme.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func actions(_ thread: StoryThread) -> some View {
        Button("Follow this story") {
            // Swaps this sheet for the follow form.
            shell.sheet = .followStory(boardID: boardID, storyID: storyID)
        }
        .buttonStyle(SquareButtonStyle())
        NotifyButton(condition: .story(boardID: boardID, storyID: thread.id, title: title(thread)),
                     about: "this story")
    }

    private func title(_ thread: StoryThread) -> String {
        latestDevelopment(thread)?.title ?? thread.titles.last?.text ?? "Untitled story"
    }

    private func latestDevelopment(_ thread: StoryThread) -> Development? {
        let aliases = Set(thread.aliases)
        for report in feed.state(boardID).reports {
            if let match = report.developments.first(where: { aliases.contains($0.id) }) { return match }
        }
        return nil
    }

    private func header(_ thread: StoryThread) -> some View {
        let development = latestDevelopment(thread)
        return VStack(alignment: .leading, spacing: 6) {
            if let status = development?.status ?? thread.points.last?.status {
                StatusTag(status: status)
            }
            Text(title(thread))
                .font(.mtsTitle)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            if let first = thread.outlets.first {
                Text("Earliest on file: \(first.name), \(time(first.publishedAt))")
                    .font(.mtsData)
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.mtsHeadline)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func outletList(_ outlets: [StoryOutlet]) -> some View {
        section("Outlets, earliest on file first") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(outlets, id: \.self) { outlet in
                    Hairline()
                    StoryOutletRow(outlet: outlet, time: time(outlet.publishedAt))
                }
            }
        }
    }

    private func titleList(_ titles: [StoryTitle]) -> some View {
        section("Lead headline over time") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(titles, id: \.self) { title in
                    Hairline()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(time(title.date)).font(.mtsData).foregroundStyle(Theme.muted)
                        Text(title.text).font(.mtsBody).foregroundStyle(Theme.ink)
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func time(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? Fmt.clock(date)
            : date.formatted(date: .abbreviated, time: .shortened)
    }
}

private struct StoryChart: View {
    let points: [StoryPoint]
    let lastSeenAt: Date

    /// The last count holds until the story was last seen.
    private var line: [StoryPoint] {
        guard var end = points.last, lastSeenAt > end.date else { return points }
        end.date = lastSeenAt
        return points + [end]
    }

    private var ticks: [Int] {
        let highest = max(1, points.map(\.outletCount).max() ?? 1)
        let step = max(1, (highest + 3) / 4)
        return Array(stride(from: 0, through: highest + step - 1, by: step))
    }

    var body: some View {
        Chart {
            ForEach(line, id: \.self) { point in
                LineMark(x: .value("Time", point.date), y: .value("Outlets", point.outletCount))
                    .interpolationMethod(.stepStart)
                    .foregroundStyle(Theme.ink)
            }
        }
        .chartYScale(domain: 0...(ticks.last ?? 1))
        .chartYAxis {
            AxisMarks(position: .leading, values: ticks) { _ in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel().font(.mtsData).foregroundStyle(Theme.muted)
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel().font(.mtsData).foregroundStyle(Theme.muted)
            }
        }
        .frame(height: 160)
        .accessibilityLabel("Number of outlets over time")
    }
}

private struct StoryOutletRow: View {
    let outlet: StoryOutlet
    let time: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let url = outlet.url {
            Button {
                openURL(url)
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isLink)
        } else {
            label.accessibilityElement(children: .combine)
        }
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(outlet.name), \(time)")
                .font(.mtsData)
                .foregroundStyle(Theme.muted)
            Text(outlet.title)
                .font(.mtsBody)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}
