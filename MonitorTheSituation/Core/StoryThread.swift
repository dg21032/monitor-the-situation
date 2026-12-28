import Foundation

/// The memory of one story across reports. Development ids can change when stories merge, so a thread keeps them all.
struct StoryPoint: Codable, Hashable, Sendable { var date: Date; var outletCount: Int; var status: DevelopmentStatus }
struct StoryOutlet: Codable, Hashable, Sendable {
    var name: String
    var title: String
    var url: URL?
    var publishedAt: Date
}
struct StoryTitle: Codable, Hashable, Sendable { var date: Date; var text: String }
struct StoryThread: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var aliases: [String]         // every development id it has had, including `id`
    var firstSeenAt: Date
    var lastSeenAt: Date
    var points: [StoryPoint]      // oldest first
    var outlets: [StoryOutlet]    // earliest published first
    var titles: [StoryTitle]      // oldest first
    var itemIDs: [String]

    /// The last point at or before `date`.
    func point(at date: Date) -> StoryPoint? { points.last { $0.date <= date } }
}
