import SwiftUI
import UIKit
import WidgetKit

/// Hands the widgets what the boards show and how to load it, and asks for a redraw when something changed.
@MainActor
final class WidgetWriter {
    private var last: WidgetBook?
    private var recipes: [UUID: WidgetRecipe] = [:]

    func write(boards: [Board], feed: FeedStore, traffic: TrafficStore, sources: [FeedSource]) {
        let held = Dictionary((SharedBox.load()?.boards ?? []).map { ($0.id, $0) }, uniquingKeysWith: { (a: WidgetBook.Entry, _: WidgetBook.Entry) -> WidgetBook.Entry in a })
        var entries: [WidgetBook.Entry] = []
        for board in boards {
            let own = entry(board, feed: feed, traffic: traffic)
            let state = feed.state(board.id)
            // A widget may have loaded this board after the app last did.
            let isBehind = held[board.id].map { ($0.updatedAt ?? .distantPast) > (state.refreshedAt ?? .distantPast) } ?? false
            entries.append(isBehind ? Self.renamed(held[board.id] ?? own, board) : own)
            let previous = isBehind ? SharedBox.recipe(board.id)?.previous ?? state.reports.first : state.reports.first
            let recipe = WidgetRecipe(board: board, sources: sources, previous: previous)
            if recipes[board.id] != recipe {
                recipes[board.id] = recipe
                SharedBox.save(recipe)
            }
        }
        for id in Set(held.keys).subtracting(boards.map(\.id)) {
            SharedBox.removeRecipe(id)
            recipes[id] = nil
        }
        var book = WidgetBook(boards: entries)
        book.dark = paint(.dark)
        book.light = paint(.light)
        book.appearance = UserDefaults.standard.string(forKey: "appearance") ?? "dark"
        book.hasPro = ProStore.shared.isPro
        guard book != last else { return }
        last = book
        SharedBox.save(book)
        WidgetCenter.shared.reloadTimelines(ofKind: "board")
    }

    private static func renamed(_ entry: WidgetBook.Entry, _ board: Board) -> WidgetBook.Entry {
        var next = entry
        next.name = board.name
        next.code = board.code
        return next
    }

    func entry(_ board: Board, feed: FeedStore, traffic: TrafficStore) -> WidgetBook.Entry {
        let state = feed.state(board.id)
        let report = state.reports.first
        let isUnread = feed.hasUnread(board.id)
        return WidgetBook.Entry(id: board.id, name: board.name, code: board.code, updatedAt: state.refreshedAt,
                                headline: report?.headline ?? "Nothing loaded yet.", newCount: isUnread ? (report?.newItemCount ?? 0) : 0,
                                stories: WidgetBook.stories(report), figures: WidgetBook.figures(board.symbols, quotes: feed.quotes),
                                note: note(board, state: state, traffic: traffic))
    }

    /// Ships and planes, or the strongest quake of the last day.
    private func note(_ board: Board, state: FeedStore.BoardState, traffic: TrafficStore) -> String {
        if let module = board.modules.first(where: { $0.kind == .traffic }) {
            let region = module.trafficRegion
            let held = traffic.snapshot(region)
            let findings = TrafficAnalyzer.findings(region: region, aircraft: held.aircraft, vessels: held.vessels ?? [],
                                                    history: held.history, transits: held.transits)
            return (findings.first { $0.isUnusual } ?? findings.first { $0.id == "tankers" })?.text ?? ""
        }
        return WidgetBook.quakeNote(state.items)
    }

    private func paint(_ style: UIUserInterfaceStyle) -> WidgetBook.Paint {
        let traits = UITraitCollection(userInterfaceStyle: style)
        func hex(_ color: Color) -> UInt32 { Color(uiColor: UIColor(color).resolvedColor(with: traits)).rgbHex }
        return WidgetBook.Paint(background: hex(Theme.background), raised: hex(Theme.raised), line: hex(Theme.line), ink: hex(Theme.ink),
                                muted: hex(Theme.muted), accent: hex(Theme.accent), onAccent: hex(Theme.onAccent),
                                up: hex(Theme.up), down: hex(Theme.down), caution: hex(Theme.caution))
    }
}

#if DEBUG
/// Every widget size with sample content, for `-widgets YES`.
struct WidgetGallery: View {
    private let book = WidgetBook.sample

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    card(0, .systemSmall, 158, 158)
                    card(1, .systemSmall, 158, 158)
                }
                card(0, .systemMedium, 330, 155)
                card(1, .systemMedium, 330, 155)
                HStack(spacing: 14) {
                    BoardWidgetView(entry: book.boards[0], paint: book.dark, family: .accessoryRectangular).frame(width: 172, height: 60)
                    BoardWidgetView(entry: book.boards[0], paint: book.dark, family: .accessoryCircular).frame(width: 60, height: 60).clipShape(Circle())
                }
                card(0, .systemLarge, 330, 345)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .background(Color(white: 0.3))
    }

    private func card(_ index: Int, _ family: WidgetFamily, _ width: CGFloat, _ height: CGFloat) -> some View {
        BoardWidgetView(entry: book.boards[index], paint: book.dark, family: family)
            .padding(14)
            .frame(width: width, height: height)
            .background(Color(hex: book.dark.background))
            .clipShape(RoundedRectangle(cornerRadius: 22))
    }
}
#endif
