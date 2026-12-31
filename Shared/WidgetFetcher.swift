import AppIntents
import Foundation
import os
import WidgetKit

/// What a widget needs to load a board by itself: its topics, feeds and symbols. Never holdings or notes.
struct WidgetRecipe: Codable, Equatable, Sendable {
    var board: Board
    var sources: [FeedSource]
    /// The report the next one is compared with, cut down to what the comparison uses.
    var previous: SitRep?

    private static let loadable: Set<ModuleKind> = [.watchlist, .chart, .feed, .media, .situation, .hazards, .traffic]

    /// Added by the user, whatever category they gave it.
    static func isCustom(_ source: FeedSource) -> Bool { !SourceCatalog.builtIn.contains { $0.id == source.id } }

    init(board: Board, sources: [FeedSource], previous: SitRep?) {
        var kept = board
        kept.modules = board.modules.filter { Self.loadable.contains($0.kind) }
        for index in kept.modules.indices { kept.modules[index].config.note = "" }
        self.board = kept
        let wanted = Set(kept.sourceIDs)
        // The store edition's topic search also looks through every feed.
        let takesAll = Edition.isStore && kept.modules.contains { $0.kind == .situation }
        self.sources = sources.filter { (source: FeedSource) -> Bool in
            takesAll || wanted.contains(source.id) || (wanted.contains(SourceCatalog.allCustom) && Self.isCustom(source))
        }
        self.previous = previous.map(Self.trimmed)
    }

    /// The modules that can load stories. A feed module whose outlets this edition doesn't have can't.
    var storyModules: [Module] {
        board.modules.filter { (module: Module) -> Bool in
            switch module.kind {
            case .hazards: return true
            case .situation: return !module.config.query.isEmpty
            case .feed, .media: return !sources(of: module).isEmpty
            default: return false
            }
        }
    }

    func sources(of module: Module) -> [FeedSource] {
        let named = Set(module.config.sourceIDs)
        let takesCustom = named.contains(SourceCatalog.allCustom)
        return sources.filter { named.contains($0.id) || (takesCustom && Self.isCustom($0)) }
    }

    static func trimmed(_ report: SitRep) -> SitRep {
        var short = report
        short.assessment = ""
        short.marketNotes = []
        short.watchNext = []
        for index in short.developments.indices { short.developments[index].itemIDs = Array(short.developments[index].itemIDs.prefix(12)) }
        return short
    }
}

/// Loads one board for its widgets, without the app. iOS gives a widget about 30 seconds, so everything stops at 18.
actor WidgetFetcher {
    static let shared = WidgetFetcher()

    /// Several widgets can show the same board, and iOS can ask twice.
    static let freshFor: TimeInterval = 15 * 60
    private static let limit: TimeInterval = 18
    /// The ship tracker has new positions every 30 minutes.
    private static let shipsFreshFor: TimeInterval = 30 * 60

    private let feeds: any FeedProviding
    private let market: any QuoteProviding
    private let hazards: any HazardProviding
    private let vessels: any VesselProviding
    private var running: [UUID: Task<Void, Never>] = [:]
    private static let log = Logger(subsystem: "com.dg21032.monitorthesituation", category: "widget")

    /// Steps and remaining memory, because iOS ends a widget that uses too much. Never headlines or symbols.
    static func note(_ step: String) {
        let left = os_proc_available_memory() / 1_048_576
        log.notice("\(step, privacy: .public), \(left, privacy: .public) MB left")
    }

    init(feeds: any FeedProviding = FeedClient(), market: (any QuoteProviding)? = nil,
         hazards: any HazardProviding = HazardClient(), vessels: (any VesselProviding)? = nil) {
        self.feeds = feeds
        self.hazards = hazards
        #if STORE_EDITION
        self.market = market ?? OpenMarketClient()
        self.vessels = vessels ?? OpenVesselClient()
        #else
        self.market = market ?? MarketClient()
        self.vessels = vessels ?? VesselClient()
        #endif
    }

    /// `isAsked` is true when the person tapped refresh, which skips the wait but not a load that just finished.
    func refresh(_ id: UUID, isAsked: Bool = false) async {
        if let already = running[id] {
            await already.value
            return
        }
        Self.note(isAsked ? "asked" : "timeline")
        guard let entry = SharedBox.load()?.boards.first(where: { $0.id == id }), let recipe = SharedBox.recipe(id) else {
            Self.note("no recipe")
            return
        }
        if let last = entry.updatedAt, Date.now.timeIntervalSince(last) < (isAsked ? 60 : Self.freshFor) {
            Self.note("still fresh")
            return
        }
        let task = Task {
            let result = await self.load(recipe, onto: entry)
            Self.note("loaded, stories \(result.entry.updatedAt != entry.updatedAt ? "new" : "kept")")
            guard result.entry != entry else { return }
            // Read again, because the app may have written meanwhile.
            guard var book = SharedBox.load(), let place = book.boards.firstIndex(where: { $0.id == id }) else { return }
            if let newer = book.boards[place].updatedAt, newer > (result.entry.updatedAt ?? .distantPast) { return }
            book.boards[place] = result.entry
            let isSaved = SharedBox.save(book)
            SharedBox.save(result.recipe)
            Self.note("saved \(isSaved)")
        }
        running[id] = task
        await task.value
        running[id] = nil
    }

    func load(_ recipe: WidgetRecipe, onto entry: WidgetBook.Entry, now: Date = .now) async -> (entry: WidgetBook.Entry, recipe: WidgetRecipe) {
        let hasStories = !recipe.storyModules.isEmpty
        async let stories = self.stories(recipe)
        async let prices = Self.within(Self.limit) { await self.quotes(Array(recipe.board.symbols.prefix(4))) }
        async let ships = Self.within(Self.limit) { await self.shipNote(recipe.board, entry: entry, now: now) }

        var next = entry
        var kept = recipe
        let quotes = await prices ?? [:]
        let found = await stories
        Self.note("\(found.items.count) stories from \(found.loaded) of \(recipe.storyModules.count) modules, \(quotes.count) prices")
        // A module that failed only shows when nothing else loaded either.
        next.problem = found.loaded == 0 ? found.problem : nil
        if found.loaded > 0 {
            let isWhole = found.problem == nil
            let previous = recipe.previous
            let since = max(previous?.createdAt ?? .distantPast, entry.updatedAt ?? .distantPast)
            let fresh = Set(found.items.filter { $0.publishedAt > since }.map(\.id))
            let report = RulesAnalyzer().analyze(AnalysisInput(board: recipe.board, items: found.items, newItemIDs: fresh, sources: recipe.sources,
                                                               quotes: Array(quotes.values), positions: [], previous: previous, now: now))
            // A quiet spell says nothing new, so what the widget showed stays.
            if !report.developments.isEmpty || entry.stories.isEmpty {
                next.headline = report.headline
                let new = WidgetBook.stories(report)
                // Stories of a module that failed are still the latest known, so they follow the new ones.
                let titles = Set(new.map(\.title))
                next.stories = Array((new + (isWhole ? [] : entry.stories.filter { !titles.contains($0.title) })).prefix(5))
                if previous != nil { next.newCount += fresh.count }
                // Compared with half a board, every story of the other half would look new next time.
                if isWhole { kept.previous = WidgetRecipe.trimmed(report) }
            }
            next.note = WidgetBook.quakeNote(found.items, now: now)
        }
        if !quotes.isEmpty { next.figures = WidgetBook.figures(recipe.board.symbols, quotes: quotes, else: entry.figures) }
        if recipe.board.modules.contains(where: { $0.kind == .traffic }) {
            if let note = await ships.flatMap({ $0 }) {
                next.note = note
                next.shipsAt = now
            } else {
                // An hours-old ship count would read as current.
                let isRecent = entry.shipsAt.map { now.timeIntervalSince($0) < 3 * 3600 } ?? false
                next.note = isRecent ? entry.note : ""
            }
        }
        // The time on the widget is the time of its stories. Without a story module, it's the time of its prices.
        if found.loaded > 0 || (!hasStories && !quotes.isEmpty) { next.updatedAt = now }
        return (next, kept)
    }

    // MARK: Loading

    /// Every module loads apart, so a slow or busy source costs only its own stories.
    private func stories(_ recipe: WidgetRecipe) async -> (items: [SignalItem], loaded: Int, problem: String?) {
        let modules = recipe.storyModules
        guard !modules.isEmpty else { return ([], 0, nil) }
        // The feeds are shared, so they load once.
        let feedTask = Task { await self.sourceItems(recipe.sources) ?? [:] }
        var byID: [String: SignalItem] = [:]
        var loaded = 0
        var problem: String?
        await withTaskGroup(of: (items: [SignalItem]?, problem: String?).self) { group in
            for module in modules {
                group.addTask {
                    let result = await Self.within(Self.limit) { () -> Result<[SignalItem], Error> in
                        do { return .success(try await self.items(module, recipe, feeds: feedTask)) } catch { return .failure(error) }
                    }
                    switch result {
                    case .success(let items): return (items, nil)
                    case .failure(let error):
                        Self.note("\(module.kind.rawValue) failed: \(error)")
                        return (nil, (error as? ServiceError) == .badStatus(429) ? "Source busy" : "Couldn't load")
                    case nil:
                        Self.note("\(module.kind.rawValue) too slow")
                        return (nil, "Too slow")
                    }
                }
            }
            for await part in group {
                if let items = part.items {
                    loaded += 1
                    for item in items { byID[item.id] = item }
                } else {
                    problem = part.problem
                }
            }
        }
        feedTask.cancel()
        let muted = recipe.board.mutedTerms.map { $0.lowercased() }.filter { !$0.isEmpty }
        let kept = byID.values.filter { muted.isEmpty || !TermMatch.matches($0, muted) }
        let newestFirst = kept.sorted { (a: SignalItem, b: SignalItem) -> Bool in
            a.publishedAt != b.publishedAt ? a.publishedAt > b.publishedAt : a.id < b.id
        }
        return (Array(newestFirst.prefix(300)), loaded, problem)
    }

    private func items(_ module: Module, _ recipe: WidgetRecipe, feeds shared: Task<[String: [SignalItem]], Never>) async throws -> [SignalItem] {
        let terms = TermMatch.terms(in: module.config.query)
        switch module.kind {
        case .feed, .media:
            let held = await shared.value
            let lists = recipe.sources(of: module).compactMap { held[$0.id] }
            guard !lists.isEmpty else { throw ServiceError.offline }
            let all = lists.flatMap { $0 }
            return module.kind == .feed || terms.isEmpty ? all : all.filter { TermMatch.matches($0, terms) }
        case .situation:
            guard Edition.isStore else { return try await feeds.search(module.config.query) }
            async let found = feeds.search(module.config.query)
            let own = await shared.value.values.joined().filter { (item: SignalItem) -> Bool in
                item.publishedAt > Date.now.addingTimeInterval(-7 * 86_400) && TermMatch.matches(item, terms)
            }
            do {
                return try await found + own
            } catch {
                if own.isEmpty { throw error }
                return own
            }
        case .hazards:
            return try await hazards.hazards()
        default:
            return []
        }
    }

    /// By source. Nil when none loaded.
    private func sourceItems(_ sources: [FeedSource]) async -> [String: [SignalItem]]? {
        let feeds = self.feeds
        return await withTaskGroup(of: (String, [SignalItem]?).self) { group in
            for source in sources {
                group.addTask { (source.id, try? await feeds.items(from: source)) }
            }
            var result: [String: [SignalItem]] = [:]
            for await (id, items) in group {
                if let items { result[id] = items }
            }
            return result.isEmpty ? nil : result
        }
    }

    private func quotes(_ symbols: [String]) async -> [String: Quote] {
        let market = self.market
        return await withTaskGroup(of: Quote?.self) { group in
            for symbol in symbols {
                group.addTask { try? await market.quote(symbol: symbol, range: .day) }
            }
            var result: [String: Quote] = [:]
            for await quote in group {
                if let quote { result[quote.symbol] = quote }
            }
            return result
        }
    }

    private func shipNote(_ board: Board, entry: WidgetBook.Entry, now: Date) async -> String? {
        guard let module = board.modules.first(where: { $0.kind == .traffic }) else { return nil }
        if let last = entry.shipsAt, now.timeIntervalSince(last) < Self.shipsFreshFor { return nil }
        let region = module.trafficRegion
        guard let report = try? await vessels.vessels(in: region) else { return nil }
        return TrafficAnalyzer.findings(region: region, aircraft: nil, vessels: report.vessels, history: []).first { $0.id == "tankers" }?.text
    }

    /// Gives up after a while even if the work ignores cancellation.
    private static func within<Value: Sendable>(_ seconds: TimeInterval, _ work: @escaping @Sendable () async -> Value) async -> Value? {
        let (stream, continuation) = AsyncStream.makeStream(of: Value.self)
        let task = Task {
            continuation.yield(await work())
            continuation.finish()
        }
        let timer = Task {
            try? await Task.sleep(for: .seconds(seconds))
            continuation.finish()
        }
        var result: Value?
        for await value in stream { result = value }
        task.cancel()
        timer.cancel()
        return result
    }
}

/// The refresh button on a Home Screen widget. It works without opening the app.
struct RefreshBoardIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh board"
    static let isDiscoverable = false

    @Parameter(title: "Board ID")
    var boardID: String

    init() {}
    init(_ id: UUID) { boardID = id.uuidString }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: boardID) { await WidgetFetcher.shared.refresh(id, isAsked: true) }
        WidgetCenter.shared.reloadTimelines(ofKind: "board")
        return .result()
    }
}
