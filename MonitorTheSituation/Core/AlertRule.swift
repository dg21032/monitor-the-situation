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
        /// A refresh of the board brings new or escalating stories.
        case boardUpdate(boardID: UUID)
        /// One story gains outlets or starts escalating. The title is for showing the rule.
        case story(boardID: UUID, storyID: String, title: String)
        /// A new earthquake at least this strong, on any board with a hazard map.
        case quake(magnitude: Double)
        /// Something unusual in the ship or plane traffic of one region.
        case traffic(regionID: String)

        /// True when both ask for the same thing. A story's title does not count.
        func isSame(as other: Condition) -> Bool {
            if case .story(let board, let story, _) = self, case .story(let otherBoard, let otherStory, _) = other {
                return board == otherBoard && story == otherStory
            }
            return self == other
        }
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
