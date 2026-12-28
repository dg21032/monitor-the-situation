import Foundation
import Observation

/// Reference data that belongs to no board: companies, symbol search and the economic calendar.
@MainActor
@Observable
final class DeskStore {
    private(set) var companies: [String: CompanyProfile] = [:]
    private(set) var companyErrors: [String: String] = [:]
    /// Oldest first.
    private(set) var events: [EconomicEvent] = []
    private(set) var eventsError: String?
    private(set) var eventsLoadedAt: Date?

    private let company: any CompanyProviding
    private let searcher: any SymbolSearching
    private let calendar: any CalendarProviding
    private let disk: DiskStore
    private var loadingCompanies: Set<String> = []
    private var isLoadingEvents = false

    init(company: any CompanyProviding, searcher: any SymbolSearching, calendar: any CalendarProviding, disk: DiskStore = .shared) {
        self.company = company
        self.searcher = searcher
        self.calendar = calendar
        self.disk = disk
        companies = disk.load("companies") ?? [:]
        events = disk.load("events") ?? []
    }

    func isLoading(_ symbol: String) -> Bool { loadingCompanies.contains(symbol) }

    /// Filings change daily at most, so a profile is kept for 12 hours.
    func loadCompany(_ symbol: String, force: Bool = false) async {
        if !force, let held = companies[symbol], Date.now.timeIntervalSince(held.fetchedAt) < 12 * 3600 { return }
        guard loadingCompanies.insert(symbol).inserted else { return }
        defer { loadingCompanies.remove(symbol) }
        do {
            companies[symbol] = try await company.company(symbol: symbol)
            companyErrors[symbol] = nil
            disk.save(companies, as: "companies")
        } catch is CancellationError {
            return
        } catch {
            companyErrors[symbol] = (error as? ServiceError)?.errorDescription ?? "Could not load this company."
        }
    }

    /// Refusals made without a contact email are worth asking about again once there is one.
    func retryAfterContactChange() {
        let refused = Array(companyErrors.keys)
        companyErrors = [:]
        let needsEvents = !events.contains { $0.source == "BLS" }
        Task {
            for symbol in refused { await loadCompany(symbol, force: true) }
            if needsEvents { await loadEvents(force: true) }
        }
    }

    func search(_ text: String) async throws -> [SymbolMatch] { try await searcher.search(text) }

    /// Covers one week back and 60 days ahead. Schedules rarely change, so they are kept for 12 hours.
    func loadEvents(force: Bool = false) async {
        if !force, let last = eventsLoadedAt, Date.now.timeIntervalSince(last) < 12 * 3600 { return }
        guard !isLoadingEvents else { return }
        isLoadingEvents = true
        defer { isLoadingEvents = false }
        do {
            let start = Date.now.addingTimeInterval(-7 * 86_400)
            let loaded = try await calendar.events(from: start, to: Date.now.addingTimeInterval(60 * 86_400))
            // A source that failed is missing from the result. Keep its saved dates and ask again in half an hour.
            let answered = Set(loaded.map(\.source))
            let kept = events.filter { !answered.contains($0.source) && $0.date >= start }
            events = (loaded + kept).sorted { (a: EconomicEvent, b: EconomicEvent) -> Bool in
                a.date != b.date ? a.date < b.date : a.id < b.id
            }
            eventsLoadedAt = kept.isEmpty ? .now : Date.now.addingTimeInterval(-11.5 * 3600)
            eventsError = nil
            disk.save(events, as: "events")
        } catch is CancellationError {
            return
        } catch {
            eventsError = (error as? ServiceError)?.errorDescription ?? "Could not load the calendar."
        }
    }
}
