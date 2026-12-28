import SwiftUI
import Charts

private struct VolumeReading {
    let latest: Double
    let average: Double

    init?(_ points: [VolumePoint]) {
        let sorted = points.sorted { $0.date < $1.date }
        guard let last = sorted.last else { return nil }
        let start = last.date.addingTimeInterval(-7 * 86400)
        let week = sorted.filter { $0.date >= start }
        latest = last.value
        average = week.map(\.value).reduce(0, +) / Double(max(1, week.count))
    }

    static func text(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...3))) + "%"
    }

    var caption: String {
        "Latest \(Self.text(latest)) of coverage, 7-day average \(Self.text(average))"
    }
}

private struct VolumeChart: View {
    let points: [VolumePoint]
    let showsAxes: Bool

    var body: some View {
        Chart {
            ForEach(points.sorted { $0.date < $1.date }) { point in
                LineMark(x: .value("Date", point.date), y: .value("Coverage", point.value))
                    .foregroundStyle(Theme.ink)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            if let reading = VolumeReading(points) {
                RuleMark(y: .value("Average", reading.average))
                    .foregroundStyle(Theme.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
        .chartYAxis {
            if showsAxes {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel().font(.mtsData).foregroundStyle(Theme.muted)
                }
            }
        }
        .chartXAxis {
            if showsAxes {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel().font(.mtsData).foregroundStyle(Theme.muted)
                }
            }
        }
        .accessibilityLabel("Coverage volume chart")
    }
}

struct VolumeTile: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let points = feed.volumes[module.config.query] ?? []
        if let reading = VolumeReading(points) {
            VStack(alignment: .leading, spacing: 6) {
                VolumeChart(points: points, showsAxes: false)
                    .allowsHitTesting(false)
                Text(reading.caption)
                    .font(.mtsData)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(3)
                    .layoutPriority(1)
            }
            .padding(10)
        } else if module.config.query.isEmpty {
            TileMessage(text: "Add a search query in the module settings.")
        } else {
            TileMessage(text: TileText.empty(isLoading: feed.refreshing.contains(board.id),
                                             error: feed.moduleErrors[module.id],
                                             fallback: TileText.waiting))
        }
    }
}

struct VolumeDetail: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let points = feed.volumes[module.config.query] ?? []
        if let reading = VolumeReading(points) {
            VStack(alignment: .leading, spacing: Theme.gap) {
                Text(module.config.query).font(.mtsTitle).foregroundStyle(Theme.ink)
                Text(reading.caption).font(.mtsData).foregroundStyle(Theme.ink)
                VolumeChart(points: points, showsAxes: true)
                    .frame(height: 280)
                Text("Share of worldwide news coverage that mentions the query over the last 7 days. The dashed line is the average.")
                    .font(.mtsCaption)
                    .foregroundStyle(Theme.muted)
            }
            .padding(Theme.gutter)
        } else {
            TileMessage(text: module.config.query.isEmpty
                        ? "Add a search query in the module settings." : TileText.waiting)
        }
    }
}
