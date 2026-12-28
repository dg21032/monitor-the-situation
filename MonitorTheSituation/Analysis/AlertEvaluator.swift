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
    }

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
