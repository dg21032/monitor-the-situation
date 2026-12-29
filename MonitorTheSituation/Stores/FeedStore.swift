import Foundation
import Observation

/// Pulls data for boards, records what was new as a dump, and files an analysis after each dump.
@MainActor
@Observable
final class FeedStore {
    struct BoardState: Codable {
        /// Newest first, capped at `FeedStore.itemLimit`.
        var items: [SignalItem] = []
        /// Item ids per module id string, newest first.
        var moduleItems: [String: [String]] = [:]
        /// The query and sources each module's items came from. A change discards the old items.
        var moduleOrigins: [String: String] = [:]
        /// Newest first.
        var dumps: [InfoDump] = []
        /// Newest first.
        var reports: [SitRep] = []
        var refreshedAt: Date?
        /// Reports created after this are unread.
        var seenAt: Date?
    }

    static let itemLimit = 400
    static let historyLimit = 40

    private(set) var states: [UUID: BoardState] = [:]
    private(set) var quotes: [String: Quote] = [:]
    /// Keyed by "SYMBOL|1D".
    private(set) var charts: [String: Quote] = [:]
    /// Keyed by query.
    private(set) var volumes: [String: [VolumePoint]] = [:]
    /// Last failure per module, cleared on success.
    private(set) var moduleErrors: [UUID: String] = [:]
    private(set) var refreshing: Set<UUID> = []
    private(set) var threads: [UUID: [StoryThread]] = [:]
    /// When each board last finished a refresh since launch, whether or not anything loaded.
    /// Saved data is shown at once but always refreshed.
    private var attemptedAt: [UUID: Date] = [:]
    private var forgotten: Set<UUID> = []
    /// Called after each successful refresh, once its report is filed.
    @ObservationIgnored var onRefresh: (@MainActor (Board) -> Void)?
    /// When each query may be asked again. Saved, so a new launch does not ask early.
    private var volumeDueAt: [String: Date] = [:]
    private var volumeBlockedUntil: Date?
    private var volumeQueue: Task<Void, Never>?
    /// GDELT allows one request every 5 seconds.
    var volumeSpacing: Duration = .seconds(6)

    private let feeds: any FeedProviding
    private let market: any QuoteProviding
    private let hazards: any HazardProviding
    private let coverage: any VolumeProviding
    private let analyzer: any SitRepAnalyzing
    private let writer: any SitRepWriting
    private let library: LibraryStore
    private let disk: DiskStore

    init(feeds: any FeedProviding, market: any QuoteProviding, hazards: any HazardProviding,
         coverage: any VolumeProviding, analyzer: any SitRepAnalyzing, writer: any SitRepWriting,
         library: LibraryStore, disk: DiskStore = .shared) {
        self.feeds = feeds
        self.market = market
        self.hazards = hazards
        self.coverage = coverage
        self.analyzer = analyzer
        self.writer = writer
        self.library = library
        self.disk = disk
        quotes = disk.load("quotes") ?? [:]
        charts = disk.load("charts") ?? [:]
        volumes = disk.load("volumes") ?? [:]
        volumeDueAt = disk.load("volumeTimes") ?? [:]
    }

    // MARK: Reading

    func state(_ boardID: UUID) -> BoardState { states[boardID] ?? BoardState() }

    func items(for module: Module, on board: Board) -> [SignalItem] {
        let state = state(board.id)
        let wanted = Set(state.moduleItems[module.id.uuidString] ?? [])
        return state.items.filter { wanted.contains($0.id) }
    }

    func latestReport(_ boardID: UUID) -> SitRep? { states[boardID]?.reports.first }

    func thread(_ developmentID: String, on boardID: UUID) -> StoryThread? {
        threads[boardID]?.first { $0.aliases.contains(developmentID) }
    }

    /// Latest known price for the board's symbols, and for holdings if it has a portfolio.
    func prices(for board: Board) -> [String: Double] {
        var symbols = board.symbols
        if board.modules.contains(where: { $0.kind == .portfolio }) { symbols += library.positions.map(\.symbol) }
        var result: [String: Double] = [:]
        for symbol in symbols {
            // A chart-only symbol has no row quote, so take whichever price is newest.
            let charted = ChartRange.allCases.compactMap { chart(symbol: symbol, range: $0) }
            let held = (quotes[symbol].map { [$0] } ?? []) + charted
            if let newest = held.max(by: { $0.asOf < $1.asOf }) { result[symbol] = newest.price }
        }
        return result
    }

    /// For a deleted board. A refresh still running for it saves nothing.
    func forget(_ boardID: UUID) {
        forgotten.insert(boardID)
        states[boardID] = nil
        threads[boardID] = nil
        attemptedAt[boardID] = nil
        pending[boardID] = nil
        disk.remove("board-\(boardID.uuidString)")
        disk.remove("threads-\(boardID.uuidString)")
    }

    func hasUnread(_ boardID: UUID) -> Bool {
        guard let state = states[boardID], let latest = state.reports.first else { return false }
        return latest.newItemCount > 0 && latest.createdAt > (state.seenAt ?? .distantPast)
    }

    func markSeen(_ boardID: UUID) {
        guard hasUnread(boardID) else { return }
        states[boardID]?.seenAt = .now
        persist(boardID)
    }

    // MARK: Refreshing

    func loadFromDisk(_ boards: [Board]) {
        for board in boards where states[board.id] == nil {
            let saved: BoardState? = disk.load("board-\(board.id.uuidString)")
            let state = saved ?? BoardState()
            states[board.id] = state
            let stored: [StoryThread]? = disk.load("threads-\(board.id.uuidString)")
            threads[board.id] = stored ?? StoryLedger.replay(state.reports, items: state.items)
        }
    }

    func isStale(_ board: Board, now: Date = .now) -> Bool {
        guard let last = attemptedAt[board.id] else { return true }
        return now.timeIntervalSince(last) >= Double(board.refreshMinutes) * 60
    }

    func refresh(_ board: Board) async {
        guard !refreshing.contains(board.id), !forgotten.contains(board.id) else { return }
        refreshing.insert(board.id)
        defer { refreshing.remove(board.id) }
        // A cancelled pass can leave loads behind, possibly from an older query.
        pending[board.id] = nil

        // Each load hops to the main actor and suspends on the network, so the modules overlap.
        var succeeded = false
        var failed = false
        await withTaskGroup(of: Bool?.self) { group in
            for module in board.modules {
                group.addTask { await self.load(module, on: board) }
            }
            for await outcome in group {
                if outcome == true { succeeded = true }
                if outcome == false { failed = true }
            }
        }
        if Task.isCancelled { return }
        saveNumbers()
        if forgotten.contains(board.id) {
            pending[board.id] = nil
            return
        }
        // A board with nothing to fetch is up to date. One where every fetch failed is not, and tries again in a minute.
        let isUpdated = succeeded || !failed
        let isPartial = retrySoon.remove(board.id) != nil
        attemptedAt[board.id] = isUpdated && !isPartial ? .now : Date.now.addingTimeInterval(60 - Double(board.refreshMinutes) * 60)
        await fileReport(for: board, isUpdated: isUpdated)
    }

    private var pending: [UUID: [UUID: [SignalItem]]] = [:]
    /// Boards whose news search was refused, so they are refreshed again in a minute.
    private var retrySoon: Set<UUID> = []

    /// True when the module fetched something, false when its fetch failed, nil when it had nothing to fetch.
    private func load(_ module: Module, on board: Board) async -> Bool? {
        var outcome: Bool?
        do {
            switch module.kind {
            case .watchlist:
                outcome = try await loadQuotes(module.config.symbols)
            case .portfolio:
                outcome = try await loadQuotes(library.positions.map(\.symbol))
            case .chart:
                if let symbol = module.config.symbols.first {
                    try await loadChart(symbol: symbol, range: module.config.range)
                    outcome = true
                }
            case .compare:
                let symbols = Array(module.config.symbols.prefix(5))
                for symbol in symbols { try await loadChart(symbol: symbol, range: module.config.range) }
                outcome = symbols.isEmpty ? nil : true
            case .world:
                outcome = try await loadQuotes(WorldMarkets.symbols)
            case .feed:
                collect(try await loadSources(module.config.sourceIDs), module, board)
                outcome = hasSources(module) ? true : nil
            case .media:
                let all = try await loadSources(module.config.sourceIDs)
                let terms = Self.terms(in: module.config.query)
                let matching = terms.isEmpty ? all : all.filter { Self.matches($0, terms) }
                collect(matching, module, board)
                outcome = hasSources(module) ? true : nil
            case .situation:
                if !module.config.query.isEmpty {
                    collect(try await searchStories(module.config.query, for: board.id), module, board)
                    outcome = true
                }
            case .hazards:
                collect(try await hazards.hazards(), module, board)
                outcome = true
            case .volume:
                queueVolume(module)
                return nil
            case .calendar, .traffic, .clocks, .notes:
                break
            }
            moduleErrors[module.id] = nil
        } catch is CancellationError {
            return nil
        } catch {
            moduleErrors[module.id] = (error as? ServiceError)?.errorDescription ?? "Could not load this module."
            return false
        }
        return outcome
    }

    /// The store edition searches one index, so matching stories from the user's own feeds and the agencies are added.
    private func searchStories(_ query: String, for boardID: UUID) async throws -> [SignalItem] {
        guard Edition.isStore else { return try await feeds.search(query) }
        let terms = Self.terms(in: query)
        async let found = feeds.search(query)
        let own = ((try? await loadSources(library.sources.map(\.id))) ?? []).filter { (item: SignalItem) -> Bool in
            // Agencies keep years of releases in their feeds.
            item.publishedAt > Date.now.addingTimeInterval(-7 * 86_400) && Self.matches(item, terms)
        }
        do {
            return try await found + own
        } catch {
            retrySoon.insert(boardID)
            if own.isEmpty { throw error }
            return own
        }
    }

    private func sources(_ ids: [String]) -> [FeedSource] {
        let named = ids.compactMap { library.source($0) }
        guard ids.contains(SourceCatalog.allCustom) else { return named }
        return named + library.customSources.filter { (source: FeedSource) -> Bool in !ids.contains(source.id) }
    }

    private func hasSources(_ module: Module) -> Bool {
        !sources(module.config.sourceIDs).isEmpty
    }

    private func volumeRefused(_ query: String, _ moduleID: UUID, until: Date) {
        volumeDueAt[query] = until
        // An older chart is still worth showing without a warning.
        moduleErrors[moduleID] = volumes[query] == nil ? "GDELT is limiting requests. Trying again after \(Fmt.clock(until))." : nil
    }

    /// Asks one query at a time, apart from the board's refresh, because the source refuses frequent callers.
    private func queueVolume(_ module: Module) {
        let query = module.config.query
        guard !query.isEmpty else { return }
        if let due = volumeDueAt[query], due > .now { return }
        // A 7-day chart has hourly points. Booked now so another board or refresh does not queue it twice.
        volumeDueAt[query] = Date.now.addingTimeInterval(60 * 60)
        let previous = volumeQueue
        volumeQueue = Task {
            await previous?.value
            await loadVolume(query, for: module.id)
            try? await Task.sleep(for: volumeSpacing)
        }
    }

    private func loadVolume(_ query: String, for moduleID: UUID) async {
        // A refusal covers this whole connection, so the queries waiting behind it hold off too.
        if let until = volumeBlockedUntil, until > .now {
            volumeRefused(query, moduleID, until: until)
            return
        }
        do {
            let points = try await coverage.volume(for: query)
            volumes[query] = points
            moduleErrors[moduleID] = nil
        } catch ServiceError.badStatus(429) {
            let until = Date.now.addingTimeInterval(30 * 60)
            volumeBlockedUntil = until
            volumeRefused(query, moduleID, until: until)
        } catch {
            volumeDueAt[query] = Date.now.addingTimeInterval(2 * 60)
            moduleErrors[moduleID] = (error as? ServiceError)?.errorDescription ?? "Could not load coverage volume."
        }
        saveNumbers()
    }

    func loadChart(symbol: String, range: ChartRange) async throws {
        charts[Self.chartKey(symbol, range)] = try await market.quote(symbol: symbol, range: range)
    }

    func chart(symbol: String, range: ChartRange) -> Quote? { charts[Self.chartKey(symbol, range)] }

    private static func chartKey(_ symbol: String, _ range: ChartRange) -> String { "\(symbol)|\(range.rawValue)" }

    /// For a symbol added outside a board refresh. A failure leaves the row marked as having no quote.
    func loadPrices(_ symbols: [String]) async { _ = try? await loadQuotes(symbols) }

    /// One bad symbol does not fail the rest. Throws only when none loaded.
    /// Returns nil when every price was recent enough to skip the network.
    private func loadQuotes(_ symbols: [String]) async throws -> Bool? {
        guard !symbols.isEmpty else { return nil }
        var loaded = 0
        var failure: Error?
        let market = self.market
        let wanted = Set(symbols).filter { symbol in
            guard let cached = quotes[symbol] else { return true }
            return Date.now.timeIntervalSince(cached.asOf) >= 20
        }
        let cachedCount = Set(symbols).count - wanted.count
        loaded = cachedCount
        await withTaskGroup(of: Result<Quote, Error>.self) { group in
            for symbol in wanted {
                group.addTask {
                    do { return .success(try await market.quote(symbol: symbol, range: .day)) } catch { return .failure(error) }
                }
            }
            for await result in group {
                switch result {
                case .success(let quote):
                    quotes[quote.symbol] = quote
                    loaded += 1
                case .failure(let error):
                    failure = error
                }
            }
        }
        if loaded == 0, let failure { throw failure }
        return wanted.isEmpty ? nil : loaded > cachedCount
    }

    private func loadSources(_ ids: [String]) async throws -> [SignalItem] {
        var result: [SignalItem] = []
        var failure: Error?
        var succeeded = false
        let feeds = self.feeds
        let wanted = sources(ids)
        await withTaskGroup(of: Result<[SignalItem], Error>.self) { group in
            for source in wanted {
                group.addTask {
                    do { return .success(try await feeds.items(from: source)) } catch { return .failure(error) }
                }
            }
            for await loaded in group {
                switch loaded {
                case .success(let items):
                    result += items
                    succeeded = true
                case .failure(let error):
                    failure = error
                }
            }
        }
        if !succeeded, let failure { throw failure }
        return result
    }

    private func collect(_ items: [SignalItem], _ module: Module, _ board: Board) {
        let muted = board.mutedTerms.map { $0.lowercased() }.filter { !$0.isEmpty }
        let kept = muted.isEmpty ? items : items.filter { !Self.matches($0, muted) }
        pending[board.id, default: [:]][module.id] = kept
    }

    private func fileReport(for board: Board, isUpdated: Bool) async {
        let incoming = pending.removeValue(forKey: board.id) ?? [:]
        var state = states[board.id] ?? BoardState()
        let now = Date.now

        var byID = Dictionary(state.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var fresh = Set<String>()
        // A module that failed to load is absent from `incoming` and keeps what it had, unless it was reconfigured.
        for module in board.modules {
            let key = module.id.uuidString
            let origin = ([module.config.query] + module.config.sourceIDs).joined(separator: "|")
            if state.moduleOrigins[key] != origin { state.moduleItems[key] = nil }
            state.moduleOrigins[key] = origin
        }
        for (moduleID, items) in incoming {
            for item in items {
                if byID[item.id] == nil { fresh.insert(item.id) }
                // An undated item is stamped at every fetch, so the first date we saw is the one to keep.
                var kept = item
                if let known = byID[item.id] { kept.publishedAt = min(known.publishedAt, item.publishedAt) }
                byID[item.id] = kept
            }
            let known = state.moduleItems[moduleID.uuidString] ?? []
            let ids = items.map(\.id)
            let idSet = Set(ids)
            state.moduleItems[moduleID.uuidString] = Array((ids + known.filter { !idSet.contains($0) }).prefix(Self.itemLimit))
        }
        // Keep only items that a current module still lists and that are not muted.
        let muted = board.mutedTerms.map { $0.lowercased() }.filter { !$0.isEmpty }
        let moduleKeys = Set(board.modules.map(\.id.uuidString))
        state.moduleItems = state.moduleItems.filter { moduleKeys.contains($0.key) }
        state.moduleOrigins = state.moduleOrigins.filter { moduleKeys.contains($0.key) }
        let listed = Set(state.moduleItems.values.joined())
        let kept = byID.values.filter { listed.contains($0.id) && (muted.isEmpty || !Self.matches($0, muted)) }
        let newestFirst = kept.sorted { (a: SignalItem, b: SignalItem) -> Bool in
            a.publishedAt != b.publishedAt ? a.publishedAt > b.publishedAt : a.id < b.id
        }
        state.items = Array(newestFirst.prefix(Self.itemLimit))
        let held = Set(state.items.map(\.id))
        fresh.formIntersection(held)
        state.moduleItems = state.moduleItems.mapValues { $0.filter(held.contains) }
        if isUpdated { state.refreshedAt = now }

        let isFirst = state.reports.isEmpty
        // A first load where everything failed gets no report, so the next good one is still the baseline.
        let nothingLoaded = state.items.isEmpty && board.modules.contains { moduleErrors[$0.id] != nil }
        guard !fresh.isEmpty || (isFirst && !nothingLoaded) else {
            states[board.id] = state
            persist(board.id)
            if isUpdated { onRefresh?(board) }
            return
        }

        if !fresh.isEmpty {
            let ids = state.items.map(\.id).filter(fresh.contains)
            state.dumps.insert(InfoDump(boardID: board.id, receivedAt: now, itemIDs: ids), at: 0)
            state.dumps = Array(state.dumps.prefix(Self.historyLimit))
        }

        let symbols = Set(board.symbols + (board.modules.contains { $0.kind == .portfolio } ? library.positions.map(\.symbol) : []))
        let input = AnalysisInput(board: board, items: state.items, newItemIDs: fresh, sources: library.sources,
                                  quotes: symbols.compactMap { quotes[$0] }, positions: library.positions,
                                  previous: state.reports.first, now: now)
        let previous = state.reports.first
        let items = state.items
        let analyzer = self.analyzer
        let draft = await Task.detached { analyzer.analyze(input) }.value
        if forgotten.contains(board.id) { return }

        state.reports.insert(draft, at: 0)
        state.reports = Array(state.reports.prefix(Self.historyLimit))
        // The user may have read the board while we were loading.
        state.seenAt = states[board.id]?.seenAt ?? state.seenAt
        states[board.id] = state
        persist(board.id)
        // From the rules draft, so the thread does not depend on the model's wording.
        let updated = StoryLedger.update(threads[board.id] ?? [], with: draft, items: items)
        threads[board.id] = updated
        disk.save(updated, as: "threads-\(board.id.uuidString)")
        // Before the rewrite below, which can take a while and changes only wording.
        if isUpdated { onRefresh?(board) }

        // Show the rules-based report at once, then replace it if the model has something better.
        let rewritten = await writer.rewrite(draft, items: items, previous: previous)
        if rewritten != draft, let index = states[board.id]?.reports.firstIndex(where: { $0.id == draft.id }) {
            states[board.id]?.reports[index] = rewritten
            persist(board.id)
        }
    }

    private func saveNumbers() {
        disk.save(quotes, as: "quotes")
        disk.save(charts, as: "charts")
        disk.save(volumes, as: "volumes")
        disk.save(volumeDueAt, as: "volumeTimes")
    }

    private func persist(_ boardID: UUID) {
        if let state = states[boardID] { disk.save(state, as: "board-\(boardID.uuidString)") }
    }

    // MARK: Matching

    /// Splits "a OR b" into lowercase terms.
    nonisolated static func terms(in query: String) -> [String] {
        query.components(separatedBy: " OR ")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"")).lowercased() }
            .filter { !$0.isEmpty }
    }

    /// True when every word of any term appears in the title or summary.
    nonisolated static func matches(_ item: SignalItem, _ terms: [String]) -> Bool {
        let text = (item.title + " " + item.summary).lowercased()
        let words = Set(text.split { !($0.isLetter || $0.isNumber) }.map(String.init))
        return terms.contains { term in
            let parts = term.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
            let long = parts.filter { $0.count > 2 }
            let needed = long.isEmpty ? parts : long
            return !needed.isEmpty && needed.allSatisfy { part in words.contains { isForm($0, of: part) } }
        }
    }

    /// Whole words only, so "war" does not match "software". Longer words may end differently: Iran, Iranian.
    nonisolated private static func isForm(_ word: String, of part: String) -> Bool {
        if word == part || word == part + "s" { return true }
        return part.count >= 4 && word.hasPrefix(part) && word.count <= part.count + 3
    }
}
