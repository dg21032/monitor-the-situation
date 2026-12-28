import Foundation

/// One scheduled data release or central bank event.
struct EconomicEvent: Identifiable, Codable, Hashable, Sendable {
    enum Importance: Int, Codable, Comparable, Sendable {
        case low, medium, high
        static func < (a: Importance, b: Importance) -> Bool { a.rawValue < b.rawValue }
    }
    /// Stable across fetches: source, title and date.
    var id: String
    var title: String
    /// "BLS", "BEA", "Federal Reserve"
    var source: String
    var date: Date
    /// False when the source gives a day but no time.
    var hasTime: Bool
    var importance: Importance
    var url: URL?
}
