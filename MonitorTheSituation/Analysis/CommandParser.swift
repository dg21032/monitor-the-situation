import Foundation

/// A symbol the app already knows about, with its name when there is one.
struct CommandSymbol: Hashable, Sendable {
    var symbol: String
    var name: String?
}

/// A current story that can be opened by its title.
struct CommandStory: Hashable, Sendable {
    var boardID: UUID
    var storyID: String
    var title: String
}

enum CommandAction: Hashable, Sendable {
    case openBoard(UUID)
    case focusBoard(UUID)
    case brief(UUID)
    case company(String)
    case openModule(boardID: UUID, moduleID: UUID)
    /// Adds a module of this kind to the current board, for when no board has one.
    case addModule(ModuleKind)
    case story(boardID: UUID, storyID: String)
    case follow(String)
    case addToWatchlist(symbol: String, boardID: UUID)
    case compare([String])
    case sheet(ShellSheet)
}

struct CommandSuggestion: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var detail: String
    var symbolName: String
    var action: CommandAction
}

/// Turns typed text into ranked suggestions. Exact matches come first and the order is deterministic.
enum CommandParser {
    static let limit = 12

    static func suggestions(for text: String, boards: [Board], currentBoardID: UUID?,
                            symbols: [CommandSymbol], stories: [CommandStory]) -> [CommandSuggestion] {
        let words = text.split { $0.isWhitespace }.map(String.init)
        var search = Search(boards: boards, current: boards.first { $0.id == currentBoardID } ?? boards.first,
                            symbols: symbols, stories: stories)
        if words.isEmpty { return search.defaults() }
        let raw = words.joined(separator: " ")
        let folded = words.map(fold)

        if folded[0] == "follow", words.count > 1 {
            return [followSuggestion(words.dropFirst().joined(separator: " "))]
        }
        search.grammar(folded)
        let query = folded.joined(separator: " ")
        search.keywords(query)
        search.matchBoards(query)
        search.matchSymbols(query)
        search.matchModuleTitles(query)
        search.matchStories(query)

        var result = search.ranked()
        if !search.hasExact { result.append(followSuggestion(raw)) }
        return result
    }

    /// Symbols from every watchlist and chart, from holdings, and from the world markets list.
    static func knownSymbols(boards: [Board], holdings: [String], names: [String: String]) -> [CommandSymbol] {
        var world: [String: String] = [:]
        for group in WorldMarkets.groups {
            for entry in group.entries { world[entry.symbol] = entry.name }
        }
        var seen = Set<String>()
        let all = boards.flatMap(\.symbols) + holdings + WorldMarkets.symbols
        return all.filter { !$0.isEmpty && seen.insert($0).inserted }.map { symbol in
            let name = world[symbol] ?? names[symbol]
            return CommandSymbol(symbol: symbol, name: name == symbol ? nil : name)
        }
    }

    static func followSuggestion(_ topic: String) -> CommandSuggestion {
        CommandSuggestion(id: "follow:\(fold(topic))", title: "Follow \(topic)",
                          detail: "New board that tracks this across outlets", symbolName: "scope",
                          action: .follow(topic))
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

// MARK: - Search

private enum Tier: Int {
    case exact, prefix, word, loose
}

private enum Rank: Int {
    case command, board, symbol, module, extra, story
}

private enum Function {
    case page, financials, filings, news, chart, alert

    init?(_ word: String) {
        switch word {
        case "des": self = .page
        case "fa", "financials": self = .financials
        case "cf", "filings": self = .filings
        case "news": self = .news
        case "gp", "chart": self = .chart
        case "alert", "alerts", "alrt": self = .alert
        default: return nil
        }
    }

    /// Words that only make sense for a security, so an unknown ticker is accepted with them.
    var takesUnknownTicker: Bool { self != .news }
}

private enum Target {
    case sheet(ShellSheet, title: String, detail: String, symbolName: String)
    case module(ModuleKind)
    case brief
    case companies
}

private struct Keyword {
    var words: [String]
    var target: Target
}

private let keywordTable: [Keyword] = [
    Keyword(words: ["overview"], target: .sheet(.overview, title: "Overview", detail: "All boards at once", symbolName: "square.grid.2x2")),
    Keyword(words: ["new board"], target: .sheet(.newBoard, title: "New board", detail: "Follow a topic or start from a template", symbolName: "plus")),
    Keyword(words: ["alerts", "alert", "alrt"], target: .sheet(.alerts, title: "Alerts", detail: "Rules and what has fired", symbolName: "bell")),
    Keyword(words: ["themes", "theme"], target: .sheet(.themes, title: "Themes", detail: "Colors and appearance", symbolName: "paintpalette")),
    Keyword(words: ["settings"], target: .sheet(.settings, title: "Settings", detail: "Keys, sources and holdings", symbolName: "gearshape")),
    Keyword(words: ["calendar", "eco", "economic calendar"], target: .module(.calendar)),
    Keyword(words: ["world markets", "world", "wei"], target: .module(.world)),
    Keyword(words: ["portfolio", "port"], target: .module(.portfolio)),
    Keyword(words: ["brief", "top"], target: .brief),
    Keyword(words: ["chart", "gp"], target: .module(.chart)),
    Keyword(words: ["compare"], target: .module(.compare)),
    Keyword(words: ["watchlist"], target: .module(.watchlist)),
    Keyword(words: ["news", "feed"], target: .module(.feed)),
    Keyword(words: ["situation"], target: .module(.situation)),
    Keyword(words: ["media", "video"], target: .module(.media)),
    Keyword(words: ["hazards", "map"], target: .module(.hazards)),
    Keyword(words: ["ships", "flights", "planes", "vessels", "boats", "traffic"], target: .module(.traffic)),
    Keyword(words: ["volume"], target: .module(.volume)),
    Keyword(words: ["clocks"], target: .module(.clocks)),
    Keyword(words: ["notes"], target: .module(.notes)),
    Keyword(words: ["des", "fa", "cf", "filings", "financials"], target: .companies),
]

private struct Search {
    let boards: [Board]
    let current: Board?
    let symbols: [CommandSymbol]
    let stories: [CommandStory]

    private struct Found {
        var suggestion: CommandSuggestion
        var tier: Tier
        var rank: Rank
        var order: Int
    }

    private var found: [Found] = []

    init(boards: [Board], current: Board?, symbols: [CommandSymbol], stories: [CommandStory]) {
        self.boards = boards
        self.current = current
        self.symbols = symbols
        self.stories = stories
    }

    var hasExact: Bool { found.contains { $0.tier == .exact } }

    func ranked() -> [CommandSuggestion] {
        let sorted = found.sorted { (a: Found, b: Found) -> Bool in
            if a.tier != b.tier { return a.tier.rawValue < b.tier.rawValue }
            if a.rank != b.rank { return a.rank.rawValue < b.rank.rawValue }
            return a.order < b.order
        }
        var seen = Set<String>()
        let unique = sorted.map(\.suggestion).filter { seen.insert($0.id).inserted }
        return Array(unique.prefix(CommandParser.limit))
    }

    mutating func defaults() -> [CommandSuggestion] {
        for keyword in keywordTable {
            if case .sheet = keyword.target { add(keyword.target, tier: .exact) }
        }
        return ranked()
    }

    private mutating func append(_ tier: Tier, _ rank: Rank, _ id: String, _ title: String, _ detail: String,
                                 _ symbolName: String, _ action: CommandAction) {
        let suggestion = CommandSuggestion(id: id, title: title, detail: detail, symbolName: symbolName, action: action)
        found.append(Found(suggestion: suggestion, tier: tier, rank: rank, order: found.count))
    }

    // MARK: Commands of more than one word

    mutating func grammar(_ words: [String]) {
        let first = words[0]
        let rest = Array(words.dropFirst())
        if first == "focus" {
            focus(rest.joined(separator: " "))
            return
        }
        if compare(words) { return }
        guard !rest.isEmpty else { return }
        if first == "add" || first == "watch" {
            addCommand(rest.joined(separator: " "))
        } else if let function = Function(first) {
            apply(function, word: first, to: rest.joined(separator: " "))
        } else if let last = words.last, let function = Function(last) {
            apply(function, word: last, to: words.dropLast().joined(separator: " "))
        }
        if let last = words.last, words.count > 1 {
            boardModule(words.dropLast().joined(separator: " "), last)
        }
    }

    private mutating func focus(_ query: String) {
        if query.isEmpty {
            if let current { appendFocus(current, tier: .exact) }
            return
        }
        for board in boards {
            if let tier = boardTier(board, query) { appendFocus(board, tier: tier) }
        }
    }

    private mutating func appendFocus(_ board: Board, tier: Tier) {
        append(tier, .command, "focus:\(board.id.uuidString)", "Focus on \(board.name)",
               "Hold this board until you exit", "viewfinder", .focusBoard(board.id))
    }

    private mutating func compare(_ words: [String]) -> Bool {
        let separators: Set<String> = ["vs", "vs.", "versus"]
        var parts: [String] = []
        if words[0] == "compare" {
            let tail = words.dropFirst().joined(separator: " ").replacingOccurrences(of: ",", with: " ")
            parts = tail.split(separator: " ").map(String.init)
                .filter { !separators.contains($0) && $0 != "and" && $0 != "with" }
        } else if words.contains(where: { separators.contains($0) }) {
            parts = words.split { separators.contains($0) }.map { $0.joined(separator: " ") }
            if parts.count < 2 { return false }
        }
        guard !parts.isEmpty else { return false }
        let resolved = parts.compactMap { operand($0) }
        guard resolved.count == parts.count else { return false }
        var seen = Set<String>()
        let unique = Array(resolved.filter { seen.insert($0).inserted }.prefix(5))
        let names = unique.joined(separator: ", ")
        append(.exact, .command, "compare:\(unique.joined(separator: ","))", "Compare \(names)",
               "One chart on the current board", "chart.line.uptrend.xyaxis", .compare(unique))
        return true
    }

    private func operand(_ text: String) -> String? {
        if let known = symbols.first(where: { isExact($0, text) }) { return known.symbol }
        if text.count >= 3, let known = symbols.first(where: { isPrefix($0, text) }) { return known.symbol }
        return ticker(text)
    }

    /// An unknown word that is shaped like a ticker.
    private func ticker(_ text: String) -> String? {
        let allowed = "abcdefghijklmnopqrstuvwxyz0123456789^.=-"
        guard !text.isEmpty, text.count <= 10, text.allSatisfy({ allowed.contains($0) }) else { return nil }
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        let isMarked = text.contains { "^.=-".contains($0) }
        let isShort = text.count <= 5 && text.allSatisfy { $0.isLetter }
        return isMarked || isShort ? text.uppercased() : nil
    }

    private mutating func addCommand(_ subject: String) {
        for keyword in keywordTable where keyword.words.contains(subject) {
            if case .module(let kind) = keyword.target {
                appendNewModule(kind, tier: .exact)
                return
            }
        }
        guard let current else { return }
        for (symbol, tier) in subjects(subject, acceptsUnknown: true).prefix(3) {
            appendWatch(symbol, on: current, tier: tier, rank: .command)
        }
    }

    private mutating func appendWatch(_ symbol: CommandSymbol, on board: Board, tier: Tier, rank: Rank) {
        append(tier, rank, "watch:\(symbol.symbol)", "Add \(symbol.symbol) to watchlist",
               "On \(board.name)", "text.badge.plus", .addToWatchlist(symbol: symbol.symbol, boardID: board.id))
    }

    /// The symbols a subject could mean, best first.
    private func subjects(_ text: String, acceptsUnknown: Bool) -> [(CommandSymbol, Tier)] {
        let exact = symbols.filter { isExact($0, text) }
        if !exact.isEmpty { return exact.map { ($0, Tier.exact) } }
        let prefixed = symbols.filter { isPrefix($0, text) }
        let typed = acceptsUnknown ? ticker(text) : nil
        // One or two letters are more likely a ticker of their own than the start of a longer one.
        if text.count >= 3, !prefixed.isEmpty { return prefixed.map { ($0, Tier.exact) } }
        var result: [(CommandSymbol, Tier)] = []
        if let typed { result.append((CommandSymbol(symbol: typed, name: nil), Tier.exact)) }
        result += prefixed.map { ($0, Tier.prefix) }
        return result
    }

    private mutating func apply(_ function: Function, word: String, to subject: String) {
        for (symbol, tier) in subjects(subject, acceptsUnknown: function.takesUnknownTicker).prefix(3) {
            appendFunction(function, symbol, tier: tier)
        }
    }

    private mutating func appendFunction(_ function: Function, _ symbol: CommandSymbol, tier: Tier) {
        let ticker = symbol.symbol
        let detail = symbol.name ?? "Company page"
        let shown = display(symbol)
        let page = CommandAction.company(ticker)
        switch function {
        case .page:
            append(tier, .command, "company:\(ticker)", "\(shown) company page", detail, "building.2", page)
        case .financials:
            append(tier, .command, "company:\(ticker)", "\(shown) financials", detail, "tablecells", page)
        case .filings:
            append(tier, .command, "company:\(ticker)", "\(shown) filings", detail, "doc.text", page)
        case .news:
            append(tier, .command, "company:\(ticker)", "\(shown) news", "Opens the company page", "newspaper", page)
        case .chart:
            if let found = chartModule(for: ticker) {
                let (board, module) = found
                append(tier, .command, "module:\(module.id.uuidString)", "\(shown) chart", "On \(board.name)",
                       "chart.xyaxis.line", .openModule(boardID: board.id, moduleID: module.id))
            } else {
                append(tier, .command, "company:\(ticker)", "\(shown) chart", detail, "chart.xyaxis.line", page)
            }
        case .alert:
            append(tier, .command, "alert:\(ticker)", "Alerts for \(shown)", "Add a rule on the alerts screen",
                   "bell", .sheet(.alerts))
        }
    }

    /// "MKT news": a module word after a board's code or name.
    private mutating func boardModule(_ subject: String, _ word: String) {
        for keyword in keywordTable where keyword.words.contains(word) {
            guard case .module(let kind) = keyword.target else { continue }
            for board in boards where boardTier(board, subject) == .exact {
                if let module = board.modules.first(where: { $0.kind == kind }) { appendModule(module, on: board, tier: .exact) }
            }
        }
    }

    // MARK: Single phrases

    mutating func keywords(_ query: String) {
        for keyword in keywordTable {
            if keyword.words.contains(query) {
                add(keyword.target, tier: .exact)
            } else if query.count >= 2, keyword.words.contains(where: { $0.hasPrefix(query) }) {
                add(keyword.target, tier: .prefix)
            }
        }
    }

    private mutating func add(_ target: Target, tier: Tier) {
        switch target {
        case .sheet(let sheet, let title, let detail, let symbolName):
            append(tier, .module, "sheet:\(sheet.id)", title, detail, symbolName, .sheet(sheet))
        case .module(let kind):
            if let found = find(kind) {
                appendModule(found.1, on: found.0, tier: tier)
            } else {
                appendNewModule(kind, tier: tier)
            }
        case .brief:
            guard let current else { return }
            append(tier, .module, "brief:\(current.id.uuidString)", "Brief", "Analysis of \(current.name)",
                   "doc.text.magnifyingglass", .brief(current.id))
        case .companies:
            for symbol in symbols.filter({ !$0.symbol.contains("^") && !$0.symbol.contains("=") }).prefix(4) {
                appendFunction(.page, symbol, tier: tier)
            }
        }
    }

    /// The current board is searched first.
    private var boardsCurrentFirst: [Board] {
        guard let current else { return boards }
        return [current] + boards.filter { $0.id != current.id }
    }

    private func find(_ kind: ModuleKind) -> (Board, Module)? {
        for board in boardsCurrentFirst {
            if let module = board.modules.first(where: { $0.kind == kind }) { return (board, module) }
        }
        return nil
    }

    private func chartModule(for symbol: String) -> (Board, Module)? {
        for board in boardsCurrentFirst {
            if let module = board.modules.first(where: { $0.kind == .chart && $0.config.symbols.first == symbol }) {
                return (board, module)
            }
        }
        return nil
    }

    private mutating func appendModule(_ module: Module, on board: Board, tier: Tier) {
        append(tier, .module, "module:\(module.id.uuidString)", "Open \(module.title)", "On \(board.name)",
               module.kind.symbol, .openModule(boardID: board.id, moduleID: module.id))
    }

    private mutating func appendNewModule(_ kind: ModuleKind, tier: Tier) {
        guard let current else { return }
        append(tier, .module, "add:\(kind.rawValue)", "Add \(kind.label.lowercased()) to \(current.name)",
               kind.summary, kind.symbol, .addModule(kind))
    }

    private func boardTier(_ board: Board, _ query: String) -> Tier? {
        let code = CommandParser.fold(board.code)
        let name = CommandParser.fold(board.name)
        if query == code || query == name { return .exact }
        if code.hasPrefix(query) || name.hasPrefix(query) { return .prefix }
        let words = name.split(separator: " ").map(String.init)
        if words.contains(query) { return .prefix }
        if query.count >= 2, words.contains(where: { $0.hasPrefix(query) }) { return .word }
        return nil
    }

    mutating func matchBoards(_ query: String) {
        for board in boards {
            guard let tier = boardTier(board, query) else { continue }
            append(tier, .board, "board:\(board.id.uuidString)", "Open \(board.name)",
                   "\(board.code), \(board.kind.label.lowercased()) board", board.symbol, .openBoard(board.id))
        }
    }

    private func isExact(_ symbol: CommandSymbol, _ query: String) -> Bool {
        let ticker = CommandParser.fold(symbol.symbol)
        if query == ticker || "^" + query == ticker { return true }
        guard let name = symbol.name else { return false }
        return query == CommandParser.fold(name)
    }

    private func isPrefix(_ symbol: CommandSymbol, _ query: String) -> Bool {
        let ticker = CommandParser.fold(symbol.symbol)
        if ticker.hasPrefix(query) || ticker.hasPrefix("^" + query) { return true }
        guard query.count >= 2, let name = symbol.name else { return false }
        return CommandParser.fold(name).hasPrefix(query)
    }

    private func display(_ symbol: CommandSymbol) -> String {
        let isCoded = symbol.symbol.contains("^") || symbol.symbol.contains("=")
        return isCoded ? symbol.name ?? symbol.symbol : symbol.symbol
    }

    mutating func matchSymbols(_ query: String) {
        var loose = 0
        for symbol in symbols {
            let tier: Tier
            if isExact(symbol, query) {
                tier = .exact
            } else if isPrefix(symbol, query) {
                tier = .prefix
            } else if query.count >= 2, let name = symbol.name,
                      CommandParser.fold(name).split(separator: " ").contains(where: { $0.hasPrefix(query) }) {
                tier = .word
            } else {
                continue
            }
            if tier != .exact {
                loose += 1
                if loose > 5 { continue }
            }
            let shown = display(symbol)
            let detail = shown == symbol.symbol ? symbol.name ?? "Company page" : symbol.symbol
            append(tier, .symbol, "company:\(symbol.symbol)", shown, detail, "building.2", .company(symbol.symbol))
            if tier == .exact, let current, isMissing(symbol.symbol, from: current) {
                appendWatch(symbol, on: current, tier: tier, rank: .extra)
            }
        }
    }

    /// True when the board has a watchlist that does not list the symbol.
    private func isMissing(_ symbol: String, from board: Board) -> Bool {
        let lists = board.modules.filter { $0.kind == .watchlist }
        return !lists.isEmpty && !lists.contains { $0.config.symbols.contains(symbol) }
    }

    mutating func matchModuleTitles(_ query: String) {
        guard query.count >= 2 else { return }
        for board in boardsCurrentFirst {
            for module in board.modules {
                let title = CommandParser.fold(module.title)
                if title == query {
                    appendModule(module, on: board, tier: .exact)
                } else if title.hasPrefix(query) {
                    appendModule(module, on: board, tier: .prefix)
                }
            }
        }
    }

    mutating func matchStories(_ query: String) {
        guard query.count >= 3 else { return }
        let wanted = query.split(separator: " ").map(String.init)
        var count = 0
        for story in stories where count < 4 {
            let title = CommandParser.fold(story.title)
            let words = title.split { !($0.isLetter || $0.isNumber) }.map(String.init)
            guard wanted.allSatisfy({ part in words.contains { $0.hasPrefix(part) } }) else { continue }
            count += 1
            let board = boards.first { $0.id == story.boardID }?.name ?? "Story"
            append(title == query ? .exact : .loose, .story, "story:\(story.boardID.uuidString):\(story.storyID)",
                   story.title, "Story on \(board)", "newspaper",
                   .story(boardID: story.boardID, storyID: story.storyID))
        }
    }
}
