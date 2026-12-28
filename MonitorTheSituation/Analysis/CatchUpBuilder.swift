import Foundation

/// What changed on a board since the user last left it.
struct CatchUp: Equatable, Sendable {
    enum Change: Equatable, Sendable { case new, rose, grew(from: Int, to: Int), quieter }
    struct Story: Identifiable, Equatable, Sendable {
        var id: String
        var title: String
        var outletCount: Int
        var change: Change
    }
    struct Move: Identifiable, Equatable, Sendable {
        var symbol: String
        var percent: Double
        var id: String { symbol }
    }
    var since: Date
    /// A refresh succeeded after `since`.
    var isChecked: Bool
    var stories: [Story]
    var moves: [Move]
}

enum CatchUpBuilder {
    private static let storyLimit = 5
    private static let moveLimit = 3
    private static let movePercent = 1.0

    static func make(mark: VisitMark, latest: SitRep?, threads: [StoryThread],
                     prices: [String: Double], refreshedAt: Date?) -> CatchUp {
        var isChecked = false
        if let refreshedAt { isChecked = refreshedAt > mark.leftAt }
        return CatchUp(since: mark.leftAt, isChecked: isChecked,
                       stories: stories(mark: mark, latest: latest, threads: threads),
                       moves: moves(old: mark.prices, new: prices))
    }

    private static func stories(mark: VisitMark, latest: SitRep?, threads: [StoryThread]) -> [CatchUp.Story] {
        guard let latest, latest.createdAt > mark.leftAt else { return [] }
        var result: [CatchUp.Story] = []
        for development in latest.developments {
            let thread = threads.first { $0.aliases.contains(development.id) }
            guard let kind = change(development, thread: thread, since: mark.leftAt) else { continue }
            result.append(CatchUp.Story(id: development.id, title: development.title,
                                        outletCount: development.sourceNames.count, change: kind))
            if result.count == storyLimit { break }
        }
        return result
    }

    private static func change(_ development: Development, thread: StoryThread?, since: Date) -> CatchUp.Change? {
        guard let point = thread?.point(at: since) else {
            let first = thread?.points.first?.status ?? development.status
            return first == .new ? CatchUp.Change.new : CatchUp.Change.rose
        }
        let count = development.sourceNames.count
        if count > point.outletCount { return .grew(from: point.outletCount, to: count) }
        if development.status == .fading && point.status != .fading { return .quieter }
        return nil
    }

    private static func moves(old: [String: Double], new: [String: Double]) -> [CatchUp.Move] {
        var result: [CatchUp.Move] = []
        for (symbol, before) in old {
            guard before != 0, let now = new[symbol] else { continue }
            let percent = (now - before) / abs(before) * 100
            if abs(percent) >= movePercent { result.append(CatchUp.Move(symbol: symbol, percent: percent)) }
        }
        result.sort { (a: CatchUp.Move, b: CatchUp.Move) -> Bool in
            abs(a.percent) != abs(b.percent) ? abs(a.percent) > abs(b.percent) : a.symbol < b.symbol
        }
        return Array(result.prefix(moveLimit))
    }
}
