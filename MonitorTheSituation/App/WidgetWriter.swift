import SwiftUI
import UIKit
import WidgetKit

/// Copies what the boards show into the folder the widgets read, and asks for a redraw when it changed.
@MainActor
final class WidgetWriter {
    private var last: WidgetBook?

    func write(boards: [Board], feed: FeedStore, traffic: TrafficStore) {
        var book = WidgetBook(boards: boards.map { entry($0, feed: feed, traffic: traffic) })
        book.dark = paint(.dark)
        book.light = paint(.light)
        book.appearance = UserDefaults.standard.string(forKey: "appearance") ?? "dark"
        book.hasPro = ProStore.shared.isPro
        guard book != last else { return }
        last = book
        SharedBox.save(book)
        WidgetCenter.shared.reloadTimelines(ofKind: "board")
    }

    func entry(_ board: Board, feed: FeedStore, traffic: TrafficStore) -> WidgetBook.Entry {
        let state = feed.state(board.id)
        let report = state.reports.first
        let stories = (report?.developments ?? []).prefix(5).map { (story: Development) -> WidgetBook.Story in
            WidgetBook.Story(title: story.title, status: story.status.label, outlets: story.sourceNames.count,
                             isMoving: story.status == .new || story.status == .escalating)
        }
        let figures = board.symbols.compactMap { feed.quotes[$0] }.prefix(4).map { (quote: Quote) -> WidgetBook.Figure in
            WidgetBook.Figure(name: WorldMarkets.name(quote.symbol) ?? quote.symbol, value: Fmt.price(quote.price),
                              change: WorldMarkets.changeText(quote), direction: quote.change)
        }
        let isUnread = feed.hasUnread(board.id)
        return WidgetBook.Entry(id: board.id, name: board.name, code: board.code, updatedAt: state.refreshedAt,
                                headline: report?.headline ?? "Nothing loaded yet.", newCount: isUnread ? (report?.newItemCount ?? 0) : 0,
                                stories: Array(stories), figures: Array(figures), note: note(board, state: state, traffic: traffic))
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
        let quakes = state.items.filter { (item: SignalItem) -> Bool in
            item.magnitude != nil && item.publishedAt > Date.now.addingTimeInterval(-86_400)
        }
        let strongest = quakes.max { (a: SignalItem, b: SignalItem) -> Bool in (a.magnitude ?? 0) < (b.magnitude ?? 0) }
        return strongest.map { "Strongest today: \($0.title)" } ?? ""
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
