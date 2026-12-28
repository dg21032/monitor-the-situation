import Foundation

/// Builds a complete situation report from counts and word overlap, with no language model.
struct RulesAnalyzer: SitRepAnalyzing {
    var clusterer: StoryClusterer = StoryClusterer()

    private static let developmentLimit = 8
    private static let matchThreshold = 0.3
    private static let fadingAge: TimeInterval = 6 * 3600
    private static let moverPercent = 2.0

    /// A clustered story with everything needed to rank and describe it.
    private struct Story {
        var development: Development
        var isHazard: Bool
    }

    func analyze(_ input: AnalysisInput) -> SitRep {
        let clustering = clusterer.cluster(input.items, now: input.now, trackedTerms: input.board.trackedTerms)
        let stories = rank(clustering, input)
        let developments = stories.prefix(Self.developmentLimit).map(\.development)
        let windowItems = clustering.clusters.flatMap(\.items)
        let outletCount = Set(windowItems.map { Self.outletKey($0.sourceName) }).count
        let top = Array(developments)

        return SitRep(
            boardID: input.board.id,
            createdAt: input.now,
            windowStart: input.previous?.createdAt ?? input.items.map(\.publishedAt).min() ?? input.now,
            headline: headline(top, input),
            assessment: assessment(top, storyCount: stories.count, itemCount: windowItems.count, outletCount: outletCount, input),
            developments: top,
            marketNotes: marketNotes(windowItems, input),
            watchNext: watchNext(top, windowItems, input),
            newItemCount: input.newItemIDs.count,
            sourceCount: outletCount,
            origin: .rules)
    }

    // MARK: Ranking

    private func rank(_ clustering: Clustering, _ input: AnalysisInput) -> [Story] {
        let matches = match(clustering, input.previous?.developments ?? [])
        var used = Set(matches.values.map(\.id))
        let weights = outletWeights(input)
        let terms = Self.trackedTerms(input.board).map { clusterer.keywords(in: $0) }.filter { !$0.isEmpty }

        var stories: [Story] = []
        for (number, cluster) in clustering.clusters.enumerated() {
            let old = matches[number]
            let identifier: String
            if let old {
                identifier = old.id
            } else {
                var candidate = Self.stableID(cluster.seedID)
                while used.contains(candidate) { candidate += "x" }
                used.insert(candidate)
                identifier = candidate
            }

            let byWeight = cluster.items.sorted { (a: SignalItem, b: SignalItem) -> Bool in
                let weightA = weights(a)
                let weightB = weights(b)
                if weightA != weightB { return weightA > weightB }
                if a.sourceName != b.sourceName { return a.sourceName < b.sourceName }
                return a.id < b.id
            }
            var outlets: [String] = []
            var outletKeys = Set<String>()
            for item in byWeight where outletKeys.insert(Self.outletKey(item.sourceName)).inserted {
                outlets.append(item.sourceName)
            }

            let latest = cluster.items.map(\.publishedAt).max() ?? input.now
            let newCount = cluster.items.filter { input.newItemIDs.contains($0.id) }.count
            let status = self.status(old: old, isFirst: input.previous == nil, newCount: newCount,
                                     itemCount: cluster.items.count, outletCount: outlets.count,
                                     age: input.now.timeIntervalSince(latest))

            var textWords = Set<String>()
            for item in cluster.items { textWords.formUnion(clusterer.keywords(in: item.title + " " + item.summary)) }
            let hits = terms.filter { (words: [String]) -> Bool in words.allSatisfy { textWords.contains($0) } }.count

            let score = self.score(cluster, outletCount: outlets.count, newCount: newCount,
                                   age: input.now.timeIntervalSince(latest), termHits: hits,
                                   weight: byWeight.first.map { weights($0) } ?? 1)

            let development = Development(
                id: identifier,
                title: title(for: cluster, weights: weights, clustering: clustering),
                status: status,
                score: score,
                sourceNames: outlets,
                itemIDs: cluster.items.map(\.id),
                previousItemCount: old?.itemIDs.count ?? cluster.items.count - newCount,
                latestAt: latest,
                keywords: cluster.keywords)
            stories.append(Story(development: development, isHazard: cluster.isHazard))
        }

        return stories.sorted { (a: Story, b: Story) -> Bool in
            let x = a.development
            let y = b.development
            if x.score != y.score { return x.score > y.score }
            if x.latestAt != y.latestAt { return x.latestAt > y.latestAt }
            return x.id < y.id
        }
    }

    /// Pairs clusters with earlier developments, best pairs first, each used at most once.
    private func match(_ clustering: Clustering, _ previous: [Development]) -> [Int: Development] {
        struct Pair {
            var score: Double
            var old: Development
            var cluster: Int
        }
        var pairs: [Pair] = []
        for (number, cluster) in clustering.clusters.enumerated() {
            let ids = Set(cluster.items.map(\.id))
            for old in previous {
                let smaller = min(ids.count, old.itemIDs.count)
                let overlap = smaller > 0 ? Double(ids.intersection(old.itemIDs).count) / Double(smaller) : 0
                var similarity = 0.0
                var wordsMatch = false
                if !cluster.isHazard {
                    let shared = Set(cluster.keywords).intersection(old.keywords)
                    similarity = clustering.similarity(cluster.keywords, old.keywords)
                    wordsMatch = shared.count >= 2
                        && shared.contains(where: { !StoryClusterer.isGeneric($0) })
                        && similarity >= Self.matchThreshold
                }
                if wordsMatch || overlap >= 0.5 {
                    pairs.append(Pair(score: similarity + overlap, old: old, cluster: number))
                }
            }
        }
        pairs.sort { (a: Pair, b: Pair) -> Bool in
            if a.score != b.score { return a.score > b.score }
            if a.old.id != b.old.id { return a.old.id < b.old.id }
            return a.cluster < b.cluster
        }
        var result: [Int: Development] = [:]
        var taken = Set<String>()
        for pair in pairs where result[pair.cluster] == nil && !taken.contains(pair.old.id) {
            result[pair.cluster] = pair.old
            taken.insert(pair.old.id)
        }
        return result
    }

    private func status(old: Development?, isFirst: Bool, newCount: Int, itemCount: Int,
                        outletCount: Int, age: TimeInterval) -> DevelopmentStatus {
        if isFirst { return .new }
        guard let old else {
            // Older items mean the story was held before but ranked below the previous report's cut.
            if newCount == itemCount { return .new }
            if newCount > 0 { return .escalating }
            return age > Self.fadingAge ? .fading : .steady
        }
        if newCount > 0 {
            let added = itemCount - old.itemIDs.count
            let moreOutlets = outletCount > old.sourceNames.count
            let moreItems = added >= 2 && Double(itemCount) >= Double(old.itemIDs.count) * 1.3
            return moreOutlets || moreItems ? .escalating : .steady
        }
        return age > Self.fadingAge ? .fading : .steady
    }

    private func score(_ cluster: StoryCluster, outletCount: Int, newCount: Int, age: TimeInterval,
                       termHits: Int, weight: Double) -> Int {
        var total: Double
        if let magnitude = cluster.items.compactMap(\.magnitude).max() {
            total = max(0, magnitude - 3) * 14
        } else {
            total = min(45, Double(outletCount - 1) * 12 + 8) + min(6, Double(cluster.items.count - 1))
        }
        let hours = max(0, age / 3600)
        total += 18 * max(0, 1 - hours / 24)
        total += min(12, Double(newCount) * 4)
        total += min(12, Double(termHits) * 6)
        total += min(14, max(-6, (weight - 1) * 16))
        return Int(min(100, max(0, total)).rounded())
    }

    /// Source weight times the highest priority of any module that carries the source.
    private func outletWeights(_ input: AnalysisInput) -> (SignalItem) -> Double {
        var sourceWeight: [String: Double] = [:]
        for source in input.sources { sourceWeight[source.id] = source.weight }
        var priorityWeight: [String: Double] = [:]
        for module in input.board.modules {
            for id in module.config.sourceIDs {
                priorityWeight[id] = max(priorityWeight[id] ?? 0, module.priority.weight)
            }
        }
        return { (item: SignalItem) -> Double in
            (sourceWeight[item.sourceID] ?? 1) * (priorityWeight[item.sourceID] ?? 1)
        }
    }

    private func title(for cluster: StoryCluster, weights: (SignalItem) -> Double, clustering: Clustering) -> String {
        struct Candidate {
            var item: SignalItem
            var weight: Double
            var penalty: Int
            var centrality: Double
        }
        let candidates: [Candidate] = cluster.items.map { (item: SignalItem) -> Candidate in
            let lower = item.title.lowercased()
            var penalty = 0
            if lower.hasPrefix("live") || lower.contains("live updates") || lower.hasSuffix("?") { penalty += 2 }
            if item.kind == .video { penalty += 1 }
            return Candidate(item: item, weight: weights(item), penalty: penalty,
                             centrality: clustering.similarity(clusterer.keywords(in: item.title), cluster.keywords))
        }
        let best = candidates.min { (a: Candidate, b: Candidate) -> Bool in
            if a.weight != b.weight { return a.weight > b.weight }
            if a.penalty != b.penalty { return a.penalty < b.penalty }
            if a.centrality != b.centrality { return a.centrality > b.centrality }
            if a.item.title.count != b.item.title.count { return a.item.title.count < b.item.title.count }
            return a.item.id < b.item.id
        }
        return Self.clean(best?.item.title ?? "Untitled")
    }

    // MARK: Headline and assessment

    private func headline(_ developments: [Development], _ input: AnalysisInput) -> String {
        guard let first = developments.first else {
            if !input.quotes.isEmpty {
                return "No recent stories on this board; \(Self.count(input.quotes.count, "price")) loaded."
            }
            return "Nothing to report yet."
        }
        if input.previous == nil {
            let only = first.sourceNames.count == 1 ? " (\(first.sourceNames[0]) only)" : ""
            let total = developments.count == 1 ? "1 story" : "\(developments.count) top stories"
            return "Baseline: \(total) on file, led by \(Self.quoted(first.title))\(only)."
        }
        let lead = developments.first(where: { $0.status == .escalating })
            ?? developments.first(where: { $0.status == .new })
            ?? first
        let title = Self.quoted(lead.title)
        let outlets = lead.sourceNames.count
        let name = lead.sourceNames.first ?? "one outlet"
        switch lead.status {
        case .escalating:
            return outlets > 1 ? "Escalating across \(outlets) outlets: \(title)." : "More coverage from \(name): \(title)."
        case .new:
            return outlets > 1 ? "New across \(outlets) outlets: \(title)." : "New, reported only by \(name): \(title)."
        case .steady:
            let by = outlets > 1 ? "" : " (\(name) only)"
            return "No major change; the top story is still \(title)\(by)."
        case .fading:
            let by = outlets > 1 ? "" : " (\(name) only)"
            return "Coverage is fading, including \(title)\(by)."
        }
    }

    private func assessment(_ developments: [Development], storyCount: Int, itemCount: Int,
                            outletCount: Int, _ input: AnalysisInput) -> String {
        guard let first = developments.first else { return emptyAssessment(input) }
        let items = Self.count(itemCount, "item")
        let outlets = Self.count(outletCount, "outlet")
        let stories = storyCount == 1 ? "1 story" : "\(storyCount) stories"
        var sentences: [String] = []
        if input.previous == nil {
            sentences.append("This is the first report for this board, so there is nothing earlier to compare.")
            sentences.append("The last 48 hours hold \(items) from \(outlets), merged into \(stories).")
        } else {
            let added = Self.count(input.newItemIDs.count, "new item")
            sentences.append("This update brought \(added); the last 48 hours hold \(items) from \(outlets), merged into \(stories).")
            sentences.append(statusSentence(developments))
        }
        if first.sourceNames.count == 1 {
            sentences.append("Only \(first.sourceNames[0]) reports the top-ranked story.")
        } else {
            sentences.append("The top-ranked story is carried by \(first.sourceNames.count) outlets.")
        }
        return sentences.joined(separator: " ")
    }

    private func statusSentence(_ developments: [Development]) -> String {
        if developments.count == 1 {
            return "The one listed story is \(developments[0].status.rawValue)."
        }
        var parts: [String] = []
        for status in [DevelopmentStatus.escalating, .new, .steady, .fading] {
            let number = developments.filter { $0.status == status }.count
            if number > 0 { parts.append("\(number) \(number == 1 ? "is" : "are") \(status.rawValue)") }
        }
        return "Of the \(developments.count) listed stories, \(Self.joined(parts))."
    }

    private func emptyAssessment(_ input: AnalysisInput) -> String {
        if !input.items.isEmpty {
            return "Nothing on this board was published in the last 48 hours. Refresh later or add another source."
        }
        let newsKinds: [ModuleKind] = [.feed, .situation, .media, .hazards]
        if !input.board.modules.contains(where: { newsKinds.contains($0.kind) }) {
            return "This board has no news modules, so there are no stories to compare. Add a news feed or situation tracker."
        }
        return "No items have arrived for this board. Check its sources and your connection, then refresh."
    }

    // MARK: Markets

    private func movers(_ quotes: [Quote]) -> [Quote] {
        var seen = Set<String>()
        return quotes
            .filter { abs($0.changePercent) > Self.moverPercent }
            .sorted { (a: Quote, b: Quote) -> Bool in
                if abs(a.changePercent) != abs(b.changePercent) { return abs(a.changePercent) > abs(b.changePercent) }
                return a.symbol < b.symbol
            }
            .filter { seen.insert($0.symbol).inserted }
    }

    private func marketNotes(_ items: [SignalItem], _ input: AnalysisInput) -> [String] {
        var notes: [String] = []
        for quote in movers(input.quotes).prefix(2) {
            let direction = quote.change > 0 ? "up" : "down"
            notes.append("\(Self.label(quote)) is \(direction) \(Self.percent(quote.changePercent)) on the day.")
        }
        if let note = portfolioNote(input) { notes.append(note) }

        let held = Set(input.positions.map(\.symbol))
        let movingFirst = movers(input.quotes).map(\.symbol)
        var symbols: [String] = []
        for symbol in movingFirst + held.sorted() + input.quotes.map(\.symbol).sorted() where !symbols.contains(symbol) {
            symbols.append(symbol)
        }
        let newest = Self.newestFirst(items)
        for symbol in symbols {
            if notes.count >= 4 { break }
            let name = input.quotes.first(where: { $0.symbol == symbol })?.name ?? ""
            guard let item = newest.first(where: { Self.mentions($0.title, symbol: symbol, name: name) }) else { continue }
            let relation = held.contains(symbol) ? "which you hold" : "which you watch"
            notes.append("\(symbol), \(relation), is in a headline from \(item.sourceName): \(Self.quoted(Self.clean(item.title))).")
        }
        return Array(notes.prefix(4))
    }

    /// Day change across holdings priced in the most common currency.
    private func portfolioNote(_ input: AnalysisInput) -> String? {
        var quotes: [String: Quote] = [:]
        for quote in input.quotes { quotes[quote.symbol] = quote }
        let priced = input.positions.filter { quotes[$0.symbol] != nil }
        var currencies: [String: Int] = [:]
        for position in priced { currencies[quotes[position.symbol]?.currency ?? "USD", default: 0] += 1 }
        let ranked = currencies.keys.sorted { (a: String, b: String) -> Bool in
            let x = currencies[a] ?? 0
            let y = currencies[b] ?? 0
            return x != y ? x > y : a < b
        }
        guard let currency = ranked.first else { return nil }

        var change = 0.0
        var base = 0.0
        var included = 0
        for position in priced {
            guard let quote = quotes[position.symbol], quote.currency == currency else { continue }
            change += position.quantity * quote.change
            base += position.quantity * quote.previousClose
            included += 1
        }
        guard base != 0 else { return nil }
        let scope = included == input.positions.count
            ? "Your portfolio is"
            : "Your priced \(currency) holdings (\(included) of \(input.positions.count)) are"
        if abs(change) < 0.005 { return "\(scope) flat on the day." }
        let style = FloatingPointFormatStyle<Double>.Currency(code: currency, locale: Locale(identifier: "en_US"))
        let direction = change > 0 ? "up" : "down"
        let sign = change > 0 ? "+" : "-"
        return "\(scope) \(direction) \(style.format(abs(change))) on the day (\(sign)\(Self.percent(change / base * 100)))."
    }

    /// Index and futures codes such as ^VIX and CL=F are hard to read, so those use the name.
    private static func label(_ quote: Quote) -> String {
        quote.symbol.contains("^") || quote.symbol.contains("=") ? quote.name : quote.symbol
    }

    /// True when a title names the ticker in capitals or the company's first distinctive word.
    static func mentions(_ title: String, symbol: String, name: String) -> Bool {
        let words = title.split(whereSeparator: { (c: Character) -> Bool in !(c.isLetter || c.isNumber) }).map(String.init)
        if !symbol.hasPrefix("^") && !symbol.contains("=") {
            let ticker = String(symbol.prefix(while: { $0 != "-" && $0 != "." }))
            if ticker.count >= 3 && ticker.allSatisfy({ $0.isLetter && $0.isUppercase }) && words.contains(ticker) {
                return true
            }
        }
        var nameWords = name.split(whereSeparator: { (c: Character) -> Bool in !(c.isLetter || c.isNumber) }).map(String.init)
        if nameWords.first?.lowercased() == "the" { nameWords.removeFirst() }
        guard let first = nameWords.first, first.count >= 4 else { return false }
        let key = first.lowercased()
        let common: Set<String> = ["american", "united", "general", "first", "national", "bank", "international",
                                   "global", "energy", "digital", "standard", "capital", "financial", "gold",
                                   "crude", "silver", "treasury", "semiconductor", "technologies", "cboe",
                                   "company", "group", "holdings", "micro", "advanced", "applied"]
        if common.contains(key) { return false }
        return words.contains { (word: String) -> Bool in
            word.lowercased() == key && (word.first?.isUppercase ?? false)
        }
    }

    // MARK: Watch next

    private func watchNext(_ developments: [Development], _ items: [SignalItem], _ input: AnalysisInput) -> [String] {
        var result: [String] = []
        let singles = developments.filter { $0.sourceNames.count == 1 }
        let thin = singles.first(where: { $0.status == .escalating })
        if let thin { result.append(secondSource(thin)) }

        for quote in movers(input.quotes) {
            if items.contains(where: { Self.mentions($0.title, symbol: quote.symbol, name: quote.name) }) { continue }
            let direction = quote.change > 0 ? "up" : "down"
            result.append("\(Self.label(quote)) is \(direction) \(Self.percent(quote.changePercent)) with no matching headline on this board.")
            break
        }

        if !items.isEmpty {
            var covered: [Set<String>] = []
            for item in items { covered.append(Set(clusterer.keywords(in: item.title + " " + item.summary))) }
            for term in Self.trackedTerms(input.board) {
                let words = clusterer.keywords(in: term)
                if words.isEmpty { continue }
                if covered.contains(where: { (set: Set<String>) -> Bool in words.allSatisfy { set.contains($0) } }) { continue }
                result.append("No coverage of \(Self.quoted(term)) in the last 48 hours.")
                break
            }
        }

        if thin == nil, let fresh = singles.first(where: { $0.status == .new }) {
            result.append(secondSource(fresh))
        }
        if let growing = developments.first(where: { $0.status == .escalating && $0.sourceNames.count > 1 }) {
            result.append("See whether \(Self.quoted(growing.title)) keeps adding outlets; it has \(growing.sourceNames.count) now.")
        }
        return Array(result.prefix(3))
    }

    private func secondSource(_ development: Development) -> String {
        let outlet = development.sourceNames.first ?? "one outlet"
        return "Wait for a second source on \(Self.quoted(development.title)). Only \(outlet) has it so far."
    }

    // MARK: Helpers

    /// Tracked terms with "a OR b" split apart, original capitals kept.
    private static func trackedTerms(_ board: Board) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in board.trackedTerms {
            for part in entry.components(separatedBy: " OR ") {
                let term = part.trimmingCharacters(in: CharacterSet(charactersIn: " \""))
                if !term.isEmpty && seen.insert(term.lowercased()).inserted { result.append(term) }
            }
        }
        return result
    }

    private static func newestFirst(_ items: [SignalItem]) -> [SignalItem] {
        items.sorted { (a: SignalItem, b: SignalItem) -> Bool in
            if a.publishedAt != b.publishedAt { return a.publishedAt > b.publishedAt }
            return a.id < b.id
        }
    }

    /// Editions of one publisher ("NYT World", "NYT Business") count as one outlet.
    static func outletKey(_ name: String) -> String {
        let lower = name.lowercased()
            .replacingOccurrences(of: "new york times", with: "nyt")
            .replacingOccurrences(of: ".com", with: "")
        let dropped: Set<String> = ["the", "world", "news", "business", "video", "online", "english"]
        let kept = lower.split(separator: " ").map(String.init).filter { !dropped.contains($0) }
        return kept.isEmpty ? lower : kept.joined(separator: " ")
    }

    /// FNV-1a, because `hashValue` changes between launches.
    private static func stableID(_ text: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return "story-" + String(hash, radix: 16)
    }

    private static func clean(_ title: String) -> String {
        title.replacingOccurrences(of: " \u{2014} ", with: ", ")
            .replacingOccurrences(of: "\u{2014}", with: ", ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func quoted(_ text: String) -> String {
        var short = text
        if short.count > 90 {
            let cut = String(short.prefix(90))
            if let space = cut.lastIndex(of: " ") {
                short = String(cut[..<space]) + "..."
            } else {
                short = cut + "..."
            }
        }
        while short.hasSuffix(".") && !short.hasSuffix("...") { short = String(short.dropLast()) }
        return "\u{201C}\(short)\u{201D}"
    }

    private static func count(_ number: Int, _ noun: String) -> String {
        "\(number) \(noun)\(number == 1 ? "" : "s")"
    }

    private static func percent(_ value: Double) -> String {
        String(format: "%.1f%%", abs(value))
    }

    private static func joined(_ parts: [String]) -> String {
        guard parts.count > 1, let last = parts.last else { return parts.first ?? "" }
        return parts.dropLast().joined(separator: ", ") + " and " + last
    }
}
