import AppIntents
import SwiftUI
import WidgetKit

struct WidgetBoard: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Board"
    static let defaultQuery = WidgetBoardQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct WidgetBoardQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [WidgetBoard] {
        all().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [WidgetBoard] { all() }

    func defaultResult() async -> WidgetBoard? { all().first }

    private func all() -> [WidgetBoard] {
        (SharedBox.load()?.boards ?? []).map { WidgetBoard(id: $0.id, name: $0.name) }
    }
}

struct ChooseBoardIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose board"
    static let description = IntentDescription("Pick the board this widget shows.")

    @Parameter(title: "Board")
    var board: WidgetBoard?
}

struct BoardTimelineEntry: TimelineEntry {
    let date: Date
    let board: WidgetBook.Entry?
    let book: WidgetBook
    var isSample = false
}

struct BoardProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BoardTimelineEntry {
        BoardTimelineEntry(date: .now, board: WidgetBook.sample.boards.first, book: .sample, isSample: true)
    }

    func snapshot(for configuration: ChooseBoardIntent, in context: Context) async -> BoardTimelineEntry {
        var shown = entry(configuration, fallback: context.isPreview)
        shown.isSample = context.isPreview
        return shown
    }

    /// Loads the board unless that happened in the last 15 minutes, then asks iOS to come back. iOS decides when it really does,
    /// and allows a widget some 40 to 70 of these a day.
    func timeline(for configuration: ChooseBoardIntent, in context: Context) async -> Timeline<BoardTimelineEntry> {
        let isLarge = context.family == .systemMedium || context.family == .systemLarge
        let before = entry(configuration, fallback: false)
        if let board = before.board, !isLarge || before.book.hasPro == true { await WidgetFetcher.shared.refresh(board.id) }
        let after = entry(configuration, fallback: false)
        let minutes: Double = after.board?.problem == nil ? 30 : 10
        return Timeline(entries: [after], policy: .after(.now.addingTimeInterval(minutes * 60)))
    }

    private func entry(_ configuration: ChooseBoardIntent, fallback: Bool) -> BoardTimelineEntry {
        guard let book = SharedBox.load(), !book.boards.isEmpty else {
            return BoardTimelineEntry(date: .now, board: fallback ? WidgetBook.sample.boards.first : nil, book: .sample)
        }
        return BoardTimelineEntry(date: .now, board: book.board(configuration.board?.id), book: book)
    }
}

private struct BoardWidgetBody: View {
    let entry: BoardTimelineEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    private var paint: WidgetBook.Paint {
        switch entry.book.appearance {
        case "light": entry.book.light
        case "system": scheme == .dark ? entry.book.dark : entry.book.light
        default: entry.book.dark
        }
    }

    /// The samples that iOS shows while someone picks a widget have every size.
    private var needsPro: Bool {
        (family == .systemMedium || family == .systemLarge) && !entry.isSample && entry.board != nil && entry.book.hasPro != true
    }

    @ViewBuilder private var content: some View {
        if needsPro {
            BoardWidgetView.proNote(paint)
        } else {
            BoardWidgetView(entry: entry.board, paint: paint, family: family)
        }
    }

    var body: some View {
        content
            .widgetURL(needsPro ? URL(string: "mts://pro") : entry.board?.url)
            .containerBackground(for: .widget) {
                let hex = paint.background
                Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
            }
    }
}

struct BoardWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "board", intent: ChooseBoardIntent.self, provider: BoardProvider()) { entry in
            BoardWidgetBody(entry: entry)
        }
        .configurationDisplayName("Board")
        .description("The latest from one of your boards.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct MonitorWidgetBundle: WidgetBundle {
    var body: some Widget {
        BoardWidget()
    }
}
