import Foundation

// MARK: - Boards

/// A standing board is a fixed set of topics (markets, daily brief).
/// An evolving board follows one situation through its tracked terms.
enum BoardKind: String, Codable, CaseIterable, Sendable {
    case standing, evolving
    var label: String { self == .standing ? "Standing" : "Evolving" }
}

struct Board: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    /// Three-letter code shown on the board strip.
    var code: String
    var symbol: String
    var kind: BoardKind
    var modules: [Module]
    /// Terms that raise an item's score. For evolving boards they also define the situation.
    var trackedTerms: [String] = []
    /// Items whose text contains any of these are dropped.
    var mutedTerms: [String] = []
    var refreshMinutes: Int = 5
    /// Hex color such as "E6F24A". Nil uses the app accent. Optional so that boards saved before it still load.
    var tint: String?

    var sourceIDs: [String] {
        var seen = Set<String>()
        return modules.flatMap(\.config.sourceIDs).filter { seen.insert($0).inserted }
    }

    var symbols: [String] {
        var seen = Set<String>()
        return modules.flatMap(\.config.symbols).filter { seen.insert($0).inserted }
    }
}

// MARK: - Modules

enum ModuleKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case watchlist, portfolio, chart, compare, world, calendar, feed, situation, media, hazards, traffic, volume, clocks, notes
    var id: String { rawValue }

    var label: String {
        switch self {
        case .watchlist: "Watchlist"
        case .portfolio: "Portfolio"
        case .chart: "Chart"
        case .compare: "Compare"
        case .world: "World markets"
        case .calendar: "Economic calendar"
        case .feed: "News feed"
        case .situation: "Situation tracker"
        case .media: "Media"
        case .hazards: "Hazard map"
        case .traffic: "Ships and planes"
        case .volume: "Coverage volume"
        case .clocks: "World clocks"
        case .notes: "Notes"
        }
    }

    var symbol: String {
        switch self {
        case .watchlist: "list.bullet.rectangle"
        case .portfolio: "briefcase"
        case .chart: "chart.xyaxis.line"
        case .compare: "chart.line.uptrend.xyaxis"
        case .world: "globe"
        case .calendar: "calendar"
        case .feed: "newspaper"
        case .situation: "scope"
        case .media: "play.rectangle"
        case .hazards: "map"
        case .traffic: "ferry"
        case .volume: "waveform.path.ecg"
        case .clocks: "clock"
        case .notes: "note.text"
        }
    }

    var summary: String {
        switch self {
        case .watchlist: "Prices for the symbols you follow"
        case .portfolio: "Holdings, day change and total return"
        case .chart: "Price history for one symbol"
        case .compare: "Up to five symbols on one chart"
        case .world: "Indexes, rates, currencies and commodities"
        case .calendar: "US data releases and Fed dates"
        case .feed: "Headlines from the outlets you pick"
        case .situation: "One story tracked across all outlets"
        case .media: "Video and image-led coverage"
        case .hazards: "Earthquakes and natural events"
        case .traffic: "Live traffic through a strait or canal"
        case .volume: "How much the world is covering a topic"
        case .clocks: "Local time and market hours"
        case .notes: "Your own running notes"
        }
    }
}

/// Drives order on the board and weight in the analysis.
enum Priority: Int, Codable, CaseIterable, Comparable, Identifiable, Sendable {
    case primary = 1, secondary = 2, background = 3
    var id: Int { rawValue }
    static func < (a: Priority, b: Priority) -> Bool { a.rawValue < b.rawValue }
    var label: String {
        switch self {
        case .primary: "P1"
        case .secondary: "P2"
        case .background: "P3"
        }
    }
    var weight: Double {
        switch self {
        case .primary: 1.5
        case .secondary: 1.0
        case .background: 0.6
        }
    }
}

enum ModuleSpan: String, Codable, CaseIterable, Identifiable, Sendable {
    case small, wide, tall
    var id: String { rawValue }
    var label: String {
        switch self {
        case .small: "Half"
        case .wide: "Wide"
        case .tall: "Tall"
        }
    }
    /// Column units consumed. The compact grid has 2 columns, the regular grid has 4.
    var columns: Int { self == .small ? 1 : 2 }
    var height: Double { self == .tall ? 380 : 190 }
}

enum ChartRange: String, Codable, CaseIterable, Identifiable, Sendable {
    case day = "1D", week = "1W", month = "1M", year = "1Y", fiveYears = "5Y"
    var id: String { rawValue }

    /// The store edition's prices are daily and go back a year.
    static let offered: [ChartRange] = Edition.isStore ? [.week, .month, .year] : allCases
}

/// Flat on purpose: each module kind reads the fields it needs.
struct ModuleConfig: Codable, Hashable, Sendable {
    var symbols: [String] = []
    var sourceIDs: [String] = []
    var query: String = ""
    var range: ChartRange = Edition.isStore ? .month : .day
    var timeZoneIDs: [String] = []
    var note: String = ""
}

struct Module: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var title: String
    var kind: ModuleKind
    var priority: Priority = .secondary
    var span: ModuleSpan = .wide
    var config: ModuleConfig = ModuleConfig()
}

// MARK: - Content

enum SignalKind: String, Codable, Sendable { case article, video, hazard }

struct SignalItem: Identifiable, Codable, Hashable, Sendable {
    /// Stable across refreshes: the item's URL, or the feed's own id.
    var id: String
    var kind: SignalKind
    var title: String
    var summary: String = ""
    var url: URL?
    var sourceID: String
    var sourceName: String
    var publishedAt: Date
    var imageURL: URL?
    var latitude: Double?
    var longitude: Double?
    /// Earthquake magnitude, when the item is an earthquake.
    var magnitude: Double?
}

struct Quote: Identifiable, Codable, Hashable, Sendable {
    var symbol: String
    var name: String
    var price: Double
    var previousClose: Double
    var currency: String = "USD"
    var points: [PricePoint] = []
    /// Open, high, low, close and volume. Optional so that quotes saved before it still load.
    var bars: [PriceBar]? = nil
    var asOf: Date
    var id: String { symbol }
    var change: Double { price - previousClose }
    /// Percent units: 1.25 means +1.25%.
    var changePercent: Double { previousClose == 0 ? 0 : change / previousClose * 100 }
}

struct PricePoint: Codable, Hashable, Identifiable, Sendable {
    var date: Date
    var value: Double
    var id: Date { date }
}

struct PriceBar: Codable, Hashable, Identifiable, Sendable {
    var date: Date
    var open: Double
    var high: Double
    var low: Double
    var close: Double
    var volume: Double
    var id: Date { date }
}

struct Position: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var symbol: String
    var quantity: Double
    /// Per share.
    var costBasis: Double
}

struct VolumePoint: Codable, Hashable, Identifiable, Sendable {
    var date: Date
    var value: Double
    var id: Date { date }
}

// MARK: - Dumps and analysis

/// The new items that arrived in one refresh of one board.
struct InfoDump: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var boardID: UUID
    var receivedAt: Date
    var itemIDs: [String]
}

enum DevelopmentStatus: String, Codable, CaseIterable, Sendable {
    case new, escalating, steady, fading
    var label: String { rawValue.capitalized }
}

/// One story, merged from every outlet that reported it.
struct Development: Identifiable, Codable, Hashable, Sendable {
    /// Stable between reports so status can be compared.
    var id: String
    var title: String
    var status: DevelopmentStatus
    /// 0...100
    var score: Int
    var sourceNames: [String]
    var itemIDs: [String]
    var previousItemCount: Int
    var latestAt: Date
    /// Normalized words that identify the story, used to match it in the next report.
    var keywords: [String]
}

/// The analysis written between two dumps.
struct SitRep: Identifiable, Codable, Hashable, Sendable {
    enum Origin: String, Codable, Sendable { case model, rules }
    var id: UUID = UUID()
    var boardID: UUID
    var createdAt: Date
    /// The window this report covers starts here.
    var windowStart: Date
    var headline: String
    /// Two or three sentences.
    var assessment: String
    var developments: [Development]
    var marketNotes: [String]
    var watchNext: [String]
    var newItemCount: Int
    var sourceCount: Int
    var origin: Origin
}
