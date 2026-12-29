import Foundation

/// What the widgets show, written by the app after every refresh. Kept small, and free of holdings and notes.
struct WidgetBook: Codable, Equatable, Sendable {
    struct Story: Codable, Hashable, Sendable {
        var title: String
        /// "New", "Escalating" and so on.
        var status: String
        var outlets: Int
        /// New or escalating.
        var isMoving: Bool
    }

    struct Figure: Codable, Hashable, Sendable {
        var name: String
        var value: String
        var change: String
        /// Above zero is up, below is down.
        var direction: Double
    }

    struct Entry: Codable, Hashable, Identifiable, Sendable {
        var id: UUID
        var name: String
        var code: String
        /// Nil until the board has loaded once.
        var updatedAt: Date?
        var headline: String
        var newCount: Int
        var stories: [Story]
        var figures: [Figure]
        /// One line on ships and planes, or the largest recent quake.
        var note: String
        var url: URL? { URL(string: "mts://board/\(id.uuidString)") }
    }

    /// 0xRRGGBB values.
    struct Paint: Codable, Equatable, Sendable {
        var background: UInt32 = 0x0A0B0C
        var raised: UInt32 = 0x1A1C1E
        var line: UInt32 = 0x2C2F32
        var ink: UInt32 = 0xF2F1EC
        var muted: UInt32 = 0x9A9A94
        var accent: UInt32 = 0xE6F24A
        var onAccent: UInt32 = 0x0A0B0C
        var up: UInt32 = 0x4CC38A
        var down: UInt32 = 0xF2555A
        var caution: UInt32 = 0xFFB000
    }

    var boards: [Entry]
    var dark = Paint()
    var light = Paint()
    /// "dark", "light" or "system", as chosen in the app.
    var appearance = "dark"

    func board(_ id: UUID?) -> Entry? { boards.first { $0.id == id } ?? boards.first }

    static let sample = WidgetBook(boards: [
        Entry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID(), name: "Strait of Hormuz", code: "STR", updatedAt: .now,
              headline: "Tanker convoy clears the strait under escort", newCount: 3, stories: [
                Story(title: "Tanker convoy clears the strait under escort", status: "New", outlets: 4, isMoving: true),
                Story(title: "Insurers cut war risk premium for crossings", status: "Escalating", outlets: 3, isMoving: true),
                Story(title: "Ministers to meet on shipping lanes Thursday", status: "Steady", outlets: 2, isMoving: false),
                Story(title: "Fujairah terminal adds berths", status: "Fading", outlets: 1, isMoving: false),
              ], figures: [], note: "7 tankers, 6 moving: 4 heading east, 2 west."),
        Entry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002") ?? UUID(), name: "Markets", code: "MKT", updatedAt: .now,
              headline: "Rates held steady as central bank signals patience", newCount: 1, stories: [
                Story(title: "Rates held steady as central bank signals patience", status: "New", outlets: 2, isMoving: true),
              ], figures: [
                Figure(name: "10-year", value: "4.12", change: "+8.0 bp", direction: 1), Figure(name: "EUR/USD", value: "1.1742", change: "+0.46%", direction: 1),
                Figure(name: "USD/JPY", value: "154.20", change: "-0.52%", direction: -1),
              ], note: ""),
    ])
}

/// The folder both the app and its widgets can read.
enum SharedBox {
    static let group = "group.com.dg21032.monitorthesituation"

    /// Nil in unsigned builds, such as the ones the tests use.
    private static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appending(path: "widgets.json")
    }

    static func load() -> WidgetBook? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WidgetBook.self, from: data)
    }

    static func save(_ book: WidgetBook) {
        guard let file, let data = try? JSONEncoder().encode(book) else { return }
        // Readable on the Lock Screen after the first unlock.
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
