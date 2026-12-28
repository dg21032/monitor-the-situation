import Foundation

/// Something the user wants to be told about.
struct AlertRule: Identifiable, Codable, Hashable, Sendable {
    enum Condition: Codable, Hashable, Sendable {
        case priceAbove(symbol: String, price: Double)
        case priceBelow(symbol: String, price: Double)
        /// Percent change on the day, either way.
        case dayMove(symbol: String, percent: Double)
        /// Any story on the board carried by at least this many outlets. Nil board means every board.
        case storyReach(boardID: UUID?, outlets: Int)
        /// A new item whose title or summary contains the term.
        case mention(boardID: UUID?, term: String)
    }
    var id: UUID = UUID()
    var condition: Condition
    var isOn = true
    var createdAt: Date = .now
}

/// One time a rule was met.
struct AlertHit: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var ruleID: UUID
    var title: String
    var detail: String
    var date: Date
    var boardID: UUID?
    var url: URL?
}
