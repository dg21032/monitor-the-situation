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

/// Loads one board for its widgets, without the app. iOS gives a widget about 30 seconds, so everything stops at 20.
actor WidgetFetcher {
    static let shared = WidgetFetcher()

    /// Several widgets can show the same board, and iOS can ask twice.
    static let freshFor: TimeInterval = 15 * 60
    private static let limit: TimeInterval = 20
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
        async let stories = Self.within(Self.limit) { () -> Result<[SignalItem], ServiceError>? in
            guard hasStories else { return nil }
            do { return .success(try await self.items(recipe)) } catch { return .failure(error as? ServiceError ?? .noData) }
        }
        async let prices = Self.within(Self.limit) { await self.quotes(Array(recipe.board.symbols.prefix(4))) }
        async let ships = Self.within(Self.limit) { await self.shipNote(recipe.board, entry: entry, now: now) }

        var next = entry
        var kept = recipe
        let quotes = await prices ?? [:]
        var found: [SignalItem]?
        next.problem = nil
        switch await stories {
        case .some(.some(.success(let items))): found = items
        case .some(.some(.failure(let error))): next.problem = error == .badStatus(429) ? "Source busy" : "Couldn't load"
        case .some(.none): break
        case .none: next.problem = "Too slow"
        }
        Self.note("\(found?.count ?? -1) stories, \(quotes.count) prices")
        if let found {
            let previous = recipe.previous
            let fresh = Set(found.filter { $0.publishedAt > (previous?.createdAt ?? .distantPast) }.map(\.id))
            let report = RulesAnalyzer().analyze(AnalysisInput(board: recipe.board, items: found, newItemIDs: fresh, sources: recipe.sources,
                                                               quotes: Array(quotes.values), positions: [], previous: previous, now: now))
            // A quiet spell says nothing new, so what the widget showed stays.
            if !report.developments.isEmpty || entry.stories.isEmpty {
                next.headline = report.headline
                next.stories = WidgetBook.stories(report)
                if previous != nil { next.newCount += fresh.count }
                kept.previous = WidgetRecipe.trimmed(report)
            }
            next.note = WidgetBook.quakeNote(found, now: now)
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
        if found != nil || (!hasStories && !quotes.isEmpty) { next.updatedAt = now }
        return (next, kept)
    }

    // MARK: Loading

    /// Throws when any part failed, so a half-loaded board never replaces a whole one.
    private func items(_ recipe: WidgetRecipe) async throws -> [SignalItem] {
        let modules = recipe.storyModules
        let needsAll = Edition.isStore && modules.contains { $0.kind == .situation }
        let loaded = await sourceItems(recipe.sources)
        Self.note("\(loaded?.count ?? 0) of \(recipe.sources.count) feeds")
        if loaded == nil, modules.contains(where: { $0.kind == .feed || $0.kind == .media }) { throw ServiceError.offline }
        let held = loaded ?? [:]

        var byID: [String: SignalItem] = [:]
        for module in modules {
            var part: [SignalItem] = []
            switch module.kind {
            case .feed, .media:
                part = recipe.sources(of: module).flatMap { held[$0.id] ?? [] }
                let terms = module.kind == .media ? TermMatch.terms(in: module.config.query) : []
                if !terms.isEmpty { part = part.filter { TermMatch.matches($0, terms) } }
            case .situation where !module.config.query.isEmpty:
                do {
                    part = try await feeds.search(module.config.query)
                } catch {
                    Self.note("search failed: \(error)")
                    throw error
                }
                if needsAll {
                    let terms = TermMatch.terms(in: module.config.query)
                    part += held.values.joined().filter { (item: SignalItem) -> Bool in
                        item.publishedAt > Date.now.addingTimeInterval(-7 * 86_400) && TermMatch.matches(item, terms)
                    }
                }
            case .hazards:
                do {
                    part = try await hazards.hazards()
                } catch {
                    Self.note("hazards failed: \(error)")
                    throw error
                }
            default:
                break
            }
            for item in part { byID[item.id] = item }
        }
        let muted = recipe.board.mutedTerms.map { $0.lowercased() }.filter { !$0.isEmpty }
        let kept = byID.values.filter { muted.isEmpty || !TermMatch.matches($0, muted) }
        return Array(kept.sorted { (a: SignalItem, b: SignalItem) -> Bool in
            a.publishedAt != b.publishedAt ? a.publishedAt > b.publishedAt : a.id < b.id
        }.prefix(300))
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
