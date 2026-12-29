import Foundation

/// What has already fired, so a rule is told once per crossing, day, story or item.
struct AlertMemory: Codable, Equatable, Sendable {
    /// Price rules that fired and wait for the price to go back.
    var latched: Set<UUID> = []
    /// Keys that start with the rule id, oldest first.
    var fired: [String] = []

    static let limit = 2000

    func hasFired(_ key: String) -> Bool { fired.contains(key) }

    mutating func record(_ key: String) {
        fired.append(key)
        if fired.count > Self.limit { fired.removeFirst(fired.count - Self.limit) }
    }

    mutating func forget(_ ruleID: UUID) {
        latched.remove(ruleID)
        fired.removeAll { $0.hasPrefix(ruleID.uuidString) }
    }
}

/// Decides which rules were just met. No side effects.
struct AlertEvaluator {
    struct Input {
        var rules: [AlertRule]
        var quotes: [String: Quote]
        /// The board that refreshed. Nil checks prices only.
        var board: Board?
        var items: [SignalItem] = []
        var newItemIDs: Set<String> = []
        var report: SitRep?
        var isFirstLoad = false
        var now: Date = .now
        /// The board's story threads.
        var threads: [StoryThread] = []
        /// Findings per region id, for the regions that traffic rules name.
        var traffic: [String: [TrafficFinding]] = [:]
    }

    /// What traffic shows this soon after a rule is made was already there to see.
    static let settleTime: TimeInterval = 10 * 60

    struct Output {
        var hits: [AlertHit]
        var memory: AlertMemory
    }

    static func evaluate(_ input: Input, memory: AlertMemory) -> Output {
        var output = Output(hits: [], memory: memory)
        for rule in input.rules where rule.isOn {
            switch rule.condition {
            case .priceAbove(let symbol, let price):
                crossing(rule, symbol: symbol, limit: price, isAbove: true, input: input, output: &output)
            case .priceBelow(let symbol, let price):
                crossing(rule, symbol: symbol, limit: price, isAbove: false, input: input, output: &output)
            case .dayMove(let symbol, let percent):
                dayMove(rule, symbol: symbol, percent: percent, input: input, output: &output)
            case .storyReach(let boardID, let outlets):
                storyReach(rule, boardID: boardID, outlets: outlets, input: input, output: &output)
            case .mention(let boardID, let term):
                mention(rule, boardID: boardID, term: term, input: input, output: &output)
            case .boardUpdate(let boardID):
                boardUpdate(rule, boardID: boardID, input: input, output: &output)
            case .story(let boardID, let storyID, let title):
                story(rule, boardID: boardID, storyID: storyID, title: title, input: input, output: &output)
            case .quake(let magnitude):
                quake(rule, magnitude: magnitude, input: input, output: &output)
            case .traffic(let regionID):
                traffic(rule, regionID: regionID, input: input, output: &output)
            }
        }
        return output
    }

    // MARK: Prices

    private static var newYork: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        return calendar
    }

    /// When the price was made. Without chart points, a weekend fetch still shows Friday's price.
    static func dataDate(_ quote: Quote) -> Date {
        if let last = quote.points.last?.date { return last }
        let calendar = newYork
        let weekday = calendar.component(.weekday, from: quote.asOf)
        let back = weekday == 7 ? 1 : weekday == 1 ? 2 : 0
        guard back > 0, let friday = calendar.date(byAdding: .day, value: -back, to: quote.asOf) else { return quote.asOf }
        return friday
    }

    static func dayKey(_ date: Date) -> String {
        let parts = newYork.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    /// The quote, unless its price is older than the rule.
    private static func quote(_ symbol: String, for rule: AlertRule, _ input: Input) -> Quote? {
        guard let quote = input.quotes[symbol], dataDate(quote) >= rule.createdAt else { return nil }
        return quote
    }

    private static func boardID(holding symbol: String, _ input: Input) -> UUID? {
        guard let board = input.board, board.symbols.contains(symbol) else { return nil }
        return board.id
    }

    private static func crossing(_ rule: AlertRule, symbol: String, limit: Double, isAbove: Bool,
                                 input: Input, output: inout Output) {
        guard let quote = quote(symbol, for: rule, input) else { return }
        let isMet = isAbove ? quote.price > limit : quote.price < limit
        let isBack = isAbove ? quote.price < limit : quote.price > limit
        if isBack { output.memory.latched.remove(rule.id) }
        guard isMet, !output.memory.latched.contains(rule.id) else { return }
        output.memory.latched.insert(rule.id)
        let side = isAbove ? "above" : "below"
        output.hits.append(AlertHit(ruleID: rule.id, title: "\(symbol) is \(side) \(Fmt.price(limit))",
                                    detail: "Now \(Fmt.price(quote.price)). Prices may be delayed.",
                                    date: input.now, boardID: boardID(holding: symbol, input)))
    }

    private static func dayMove(_ rule: AlertRule, symbol: String, percent: Double, input: Input, output: inout Output) {
        guard let quote = quote(symbol, for: rule, input), percent > 0, abs(quote.changePercent) >= percent else { return }
        let key = "\(rule.id.uuidString)|day|\(dayKey(dataDate(quote)))"
        guard !output.memory.hasFired(key) else { return }
        output.memory.record(key)
        let direction = quote.changePercent >= 0 ? "up" : "down"
        let size = String(format: "%.2f%%", abs(quote.changePercent))
        output.hits.append(AlertHit(ruleID: rule.id, title: "\(symbol) is \(direction) \(size) on the day",
                                    detail: "Now \(Fmt.price(quote.price)). Prices may be delayed.",
                                    date: input.now, boardID: boardID(holding: symbol, input)))
    }

    // MARK: Stories

    private static func storyReach(_ rule: AlertRule, boardID: UUID?, outlets: Int, input: Input, output: inout Output) {
        guard let board = input.board, boardID == nil || boardID == board.id,
              !input.isFirstLoad, let report = input.report, report.createdAt >= rule.createdAt else { return }
        for development in report.developments {
            guard development.sourceNames.count >= outlets, development.latestAt >= rule.createdAt else { continue }
            let key = "\(rule.id.uuidString)|story|\(development.id)"
            guard !output.memory.hasFired(key) else { continue }
            output.memory.record(key)
            let url = input.items.first { development.itemIDs.contains($0.id) && $0.url != nil }?.url
            output.hits.append(AlertHit(ruleID: rule.id, title: development.title,
                                        detail: "Carried by \(development.sourceNames.count) outlets on \(board.name).",
                                        date: input.now, boardID: board.id, url: url))
        }
    }

    private static func boardUpdate(_ rule: AlertRule, boardID: UUID, input: Input, output: inout Output) {
        guard let board = input.board, board.id == boardID, !input.isFirstLoad,
              let report = input.report, report.createdAt >= rule.createdAt else { return }
        let prefix = "\(rule.id.uuidString)|update|"
        let found = report.developments.filter { (development: Development) -> Bool in
            guard development.status == .new || development.status == .escalating,
                  development.latestAt >= rule.createdAt else { return false }
            // A story keeps its old ids in its thread, so a new id is not a new story.
            let thread = input.threads.first { (thread: StoryThread) -> Bool in thread.aliases.contains(development.id) }
            let ids: [String] = (thread?.aliases ?? []) + [development.id]
            return !ids.contains { (id: String) -> Bool in output.memory.hasFired(prefix + id) }
        }
        guard let top = found.first else { return }
        for development in found { output.memory.record(prefix + development.id) }
        let count = found.count == 1 ? "1 new story" : "\(found.count) new stories"
        let url = input.items.first { top.itemIDs.contains($0.id) && $0.url != nil }?.url
        output.hits.append(AlertHit(ruleID: rule.id, title: "\(board.name): \(count)", detail: top.title,
                                    date: input.now, boardID: board.id, url: url))
    }

    private static func story(_ rule: AlertRule, boardID: UUID, storyID: String, title: String,
                              input: Input, output: inout Output) {
        guard let board = input.board, board.id == boardID, !input.isFirstLoad,
              let report = input.report, report.createdAt >= rule.createdAt,
              let thread = input.threads.first(where: { $0.aliases.contains(storyID) }),
              let latest = thread.points.last else { return }

        // Grown since the last time told, or since the rule was made.
        let countPrefix = "\(rule.id.uuidString)|story|"
        let told: Int = output.memory.fired.compactMap { (key: String) -> Int? in
            key.hasPrefix(countPrefix) ? Int(key.dropFirst(countPrefix.count)) : nil
        }.max() ?? 0
        let atStart: Int = thread.point(at: rule.createdAt)?.outletCount
            ?? thread.points.first?.outletCount ?? latest.outletCount
        let hasGrown = latest.outletCount - max(atStart, told) >= 2

        // Where the present run of escalating points began.
        var runStart: Date?
        for point in thread.points.reversed() {
            guard point.status == .escalating else { break }
            runStart = point.date
        }
        let runKey: String? = runStart.map { (date: Date) -> String in
            "\(rule.id.uuidString)|escalating|\(Int(date.timeIntervalSince1970))"
        }
        var hasTurned = false
        if let runStart, let runKey {
            hasTurned = runStart > rule.createdAt && !output.memory.hasFired(runKey)
        }
        guard hasGrown || hasTurned else { return }

        if let runKey, !output.memory.hasFired(runKey) { output.memory.record(runKey) }
        output.memory.record(countPrefix + String(latest.outletCount))
        let carried = "carried by \(latest.outletCount) outlets on \(board.name)."
        let detail = hasTurned ? "Now escalating, \(carried)" : "Now \(carried)"
        output.hits.append(AlertHit(ruleID: rule.id, title: title, detail: detail,
                                    date: input.now, boardID: board.id, url: thread.outlets.last?.url))
    }

    // MARK: Hazards and traffic

    private static func quake(_ rule: AlertRule, magnitude: Double, input: Input, output: inout Output) {
        guard let board = input.board, !input.isFirstLoad,
              board.modules.contains(where: { $0.kind == .hazards }) else { return }
        for item in input.items where item.kind == .hazard && item.publishedAt >= rule.createdAt {
            guard let size = item.magnitude, size >= magnitude else { continue }
            let key = "\(rule.id.uuidString)|quake|\(item.id)"
            guard !output.memory.hasFired(key) else { continue }
            output.memory.record(key)
            output.hits.append(AlertHit(ruleID: rule.id, title: String(format: "M %.1f earthquake", size),
                                        detail: item.title, date: input.now, boardID: board.id, url: item.url))
        }
    }

    private static func traffic(_ rule: AlertRule, regionID: String, input: Input, output: inout Output) {
        let name = TrafficRegion.preset(regionID)?.name ?? "Traffic"
        let isSettling = input.now.timeIntervalSince(rule.createdAt) < settleTime
        let shown = input.board.flatMap { (board: Board) -> UUID? in
            board.modules.contains { $0.kind == .traffic && $0.config.query == regionID } ? board.id : nil
        }
        // Daily crossings are a week old and can stay unusual for months, so they are left to the map.
        for finding in input.traffic[regionID] ?? [] where finding.isUnusual && finding.id != "transits" {
            let key = "\(rule.id.uuidString)|traffic|\(finding.id)|\(dayKey(input.now))"
            guard !output.memory.hasFired(key) else { continue }
            output.memory.record(key)
            guard !isSettling else { continue }
            output.hits.append(AlertHit(ruleID: rule.id, title: "\(name): unusual traffic", detail: finding.text,
                                        date: input.now, boardID: shown))
        }
    }

    private static func mention(_ rule: AlertRule, boardID: UUID?, term: String, input: Input, output: inout Output) {
        guard let board = input.board, boardID == nil || boardID == board.id, !input.isFirstLoad else { return }
        let terms = FeedStore.terms(in: term)
        guard !terms.isEmpty else { return }
        let found = input.items.filter { item in
            input.newItemIDs.contains(item.id) && item.publishedAt >= rule.createdAt
                && !output.memory.hasFired(mentionKey(rule, item)) && FeedStore.matches(item, terms)
        }
        guard let first = found.first else { return }
        for item in found { output.memory.record(mentionKey(rule, item)) }
        let isOne = found.count == 1
        let title = isOne ? "New story mentions \(term)" : "\(found.count) new stories mention \(term)"
        let detail = isOne ? first.title : "\(first.title) (and \(found.count - 1) more)"
        output.hits.append(AlertHit(ruleID: rule.id, title: title, detail: detail,
                                    date: input.now, boardID: board.id, url: first.url))
    }

    private static func mentionKey(_ rule: AlertRule, _ item: SignalItem) -> String {
        "\(rule.id.uuidString)|item|\(item.id)"
    }
}
