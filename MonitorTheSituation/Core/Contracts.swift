import Foundation

/// Every network client throws this, so tiles can show one consistent message.
enum ServiceError: LocalizedError, Equatable, Sendable {
    case badURL, badStatus(Int), decoding, missingKey, noData, offline
    var errorDescription: String? {
        switch self {
        case .badURL: "The address is not valid."
        case .badStatus(429): "This source is busy. Trying again soon."
        case .badStatus(let code): "The source returned an error (\(code))."
        case .decoding: "The source sent data the app could not read."
        case .missingKey: "Add an API key in Settings."
        case .noData: "The source has no data for this."
        case .offline: "You appear to be offline."
        }
    }
}

protocol QuoteProviding: Sendable {
    func quote(symbol: String, range: ChartRange) async throws -> Quote
}

protocol FeedProviding: Sendable {
    func items(from source: FeedSource) async throws -> [SignalItem]
    /// Searches news across all outlets. `query` may contain OR.
    func search(_ query: String) async throws -> [SignalItem]
}

protocol HazardProviding: Sendable {
    func hazards() async throws -> [SignalItem]
}

protocol VolumeProviding: Sendable {
    /// Share of worldwide coverage that mentions the query, over the last 7 days.
    func volume(for query: String) async throws -> [VolumePoint]
}

protocol CompanyProviding: Sendable {
    /// Throws `ServiceError.noData` for anything that does not file with the SEC.
    func company(symbol: String) async throws -> CompanyProfile
}

protocol SymbolSearching: Sendable {
    func search(_ text: String) async throws -> [SymbolMatch]
}

protocol CalendarProviding: Sendable {
    /// Oldest first. One source failing does not fail the rest.
    func events(from start: Date, to end: Date) async throws -> [EconomicEvent]
}

protocol AircraftProviding: Sendable {
    func aircraft(in region: TrafficRegion) async throws -> [Aircraft]
}

protocol VesselProviding: Sendable {
    func vessels(in region: TrafficRegion) async throws -> VesselReport
}

protocol TransitProviding: Sendable {
    /// Ships through a passage per day, oldest first.
    func transits(passage: String) async throws -> [DailyTransits]
}

struct AnalysisInput: Sendable {
    var board: Board
    /// Everything currently held for the board, newest first.
    var items: [SignalItem]
    /// Items that arrived in the latest dump.
    var newItemIDs: Set<String>
    var sources: [FeedSource]
    var quotes: [Quote]
    var positions: [Position]
    var previous: SitRep?
    var now: Date
}

/// Deterministic. Produces a complete report without a language model.
protocol SitRepAnalyzing: Sendable {
    func analyze(_ input: AnalysisInput) -> SitRep
}

/// Rewrites headline, assessment and watchNext with a language model.
/// Returns the input unchanged when no model is available or the call fails.
protocol SitRepWriting: Sendable {
    func rewrite(_ report: SitRep, items: [SignalItem], previous: SitRep?) async -> SitRep
}
