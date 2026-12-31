import Foundation
import Security

/// What the widgets show, written by the app after every refresh, and by the widgets when they load by themselves. Kept small, and free of holdings and notes.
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
        /// Why the last try by a widget brought no stories, such as "Source busy". Nil when it worked.
        var problem: String?
        /// When a widget last counted ships by itself.
        var shipsAt: Date?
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
    /// Medium and large widgets are part of Pro. Nil in a book saved before Pro existed.
    var hasPro: Bool?

    func board(_ id: UUID?) -> Entry? { boards.first { $0.id == id } ?? boards.first }

    static func stories(_ report: SitRep?) -> [Story] {
        (report?.developments ?? []).prefix(5).map { (story: Development) -> Story in
            Story(title: story.title, status: story.status.label, outlets: story.sourceNames.count,
                  isMoving: story.status == .new || story.status == .escalating)
        }
    }

    /// Up to four, in the board's order. A price that didn't load keeps its earlier figure.
    static func figures(_ symbols: [String], quotes: [String: Quote], else earlier: [Figure] = []) -> [Figure] {
        symbols.prefix(4).compactMap { (symbol: String) -> Figure? in
            let name = WorldMarkets.name(symbol) ?? symbol
            guard let quote = quotes[symbol] else { return earlier.first { $0.name == name } }
            return Figure(name: name, value: Fmt.price(quote.price), change: WorldMarkets.changeText(quote), direction: quote.change)
        }
    }

    static func quakeNote(_ items: [SignalItem], now: Date = .now) -> String {
        let quakes = items.filter { (item: SignalItem) -> Bool in
            item.magnitude != nil && item.publishedAt > now.addingTimeInterval(-86_400)
        }
        let strongest = quakes.max { (a: SignalItem, b: SignalItem) -> Bool in (a.magnitude ?? 0) < (b.magnitude ?? 0) }
        return strongest.map { "Strongest today: \($0.title)" } ?? ""
    }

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

/// Keychain items that both the app and its widgets read and write: what the widgets show, and one recipe per board.
/// Both list the same access group first in Shared.entitlements, so no group is named here.
enum SharedBox {
    static func load() -> WidgetBook? { read("book") }
    @discardableResult static func save(_ book: WidgetBook) -> Bool { write(book, "book") }

    static func recipe(_ boardID: UUID) -> WidgetRecipe? { read("recipe-" + boardID.uuidString) }
    @discardableResult static func save(_ recipe: WidgetRecipe) -> Bool { write(recipe, "recipe-" + recipe.board.id.uuidString) }
    static func removeRecipe(_ boardID: UUID) { SecItemDelete(item("recipe-" + boardID.uuidString) as CFDictionary) }

    private static func item(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "widgets", kSecAttrAccount as String: account]
    }

    private static func read<Value: Decodable>(_ account: String) -> Value? {
        var query = item(account)
        query[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    private static func write<Value: Encodable>(_ value: Value, _ account: String) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        // Readable on the Lock Screen after the first unlock, and never copied to another device.
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(item(account) as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(item(account).merging(values) { (_: Any, new: Any) -> Any in new } as CFDictionary, nil) == errSecSuccess
    }
}
