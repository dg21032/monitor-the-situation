import Foundation

/// Items from one or more outlets that tell the same story.
struct StoryCluster: Sendable {
    /// Newest first.
    var items: [SignalItem]
    /// Normalized words, most representative first.
    var keywords: [String]
    /// The earliest item. It does not change as later coverage arrives.
    var seedID: String
    var isHazard: Bool
}

struct Clustering: Sendable {
    /// Ordered by the publication time of each seed item.
    var clusters: [StoryCluster]
    var weights: [String: Double]
    var unseenWeight: Double

    func weight(_ term: String) -> Double { weights[term] ?? unseenWeight }

    /// Weighted Jaccard similarity of two keyword lists, 0...1.
    func similarity(_ a: [String], _ b: [String]) -> Double {
        let left = Set(a)
        let right = Set(b)
        var shared = 0.0
        var total = 0.0
        for term in left.union(right).sorted() {
            let value = weight(term)
            total += value
            if left.contains(term) && right.contains(term) { shared += value }
        }
        return total > 0 ? shared / total : 0
    }
}

struct StoryClusterer: Sendable {
    var threshold: Double = 0.26
    var window: TimeInterval = 48 * 3600

    private static let maxKeywords = 10
    private static let dampedFactor = 0.5
    /// Outlets word titles differently but open with the same facts, so the lead sentence counts almost as much.
    private static let summaryFactor = 0.7
    private static let summaryLimit = 160

    private static let stopwords: Set<String> = [
        "the", "and", "for", "with", "from", "into", "over", "under", "after", "before", "near", "amid",
        "about", "against", "between", "during", "without", "within", "through", "off", "out", "its", "his",
        "her", "their", "they", "them", "this", "that", "these", "those", "are", "was", "were", "been",
        "being", "has", "have", "had", "will", "would", "could", "should", "may", "might", "can", "not",
        "but", "who", "what", "when", "where", "why", "how", "says", "say", "said", "new", "more", "than",
        "then", "now", "also", "just", "live", "update", "updates", "latest", "news", "video", "watch",
        "report", "reports", "reported", "one", "two", "you", "your", "our", "all", "any", "some", "most",
        "other", "another", "still", "here", "there", "again", "via", "per", "yet"
    ]

    private static let aliases: [String: String] = [
        "iranian": "iran", "israeli": "israel", "russian": "russia", "chinese": "china",
        "ukrainian": "ukraine", "american": "america", "taiwanese": "taiwan",
        "seizure": "seize", "seizures": "seize"
    ]

    /// Words that many unrelated headlines share. They count for less, and cannot join two items alone.
    private static let genericWords = """
    strait sea gulf bay region city island north south east west northern southern eastern western \
    middle central strike attack unveils launches raises holds jumps slides forces faces hits kills \
    rates interest prices drone earthquake wildfire flood chip evacuate evacuations tensions talks supply
    """

    private static let generic: Set<String> = Set(genericWords.split(separator: " ").map { stem(String($0)) })

    static func isGeneric(_ term: String) -> Bool { generic.contains(term) }

    // MARK: Words

    /// Sorted, unique, normalized words of a title or any other text.
    func keywords(in text: String) -> [String] {
        let folded = text
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "'s ", with: " ")
            .replacingOccurrences(of: "'", with: "")
        var result = Set<String>()
        for piece in folded.split(whereSeparator: { (c: Character) -> Bool in !(c.isLetter || c.isNumber) }) {
            var word = String(piece)
            if word.count < 3 || Self.stopwords.contains(word) { continue }
            word = Self.aliases[word] ?? word
            word = Self.stem(word)
            if word.count >= 3 { result.insert(word) }
        }
        return result.sorted()
    }

    /// Light stemming: plurals, -ing, -ed and a final e.
    private static func stem(_ input: String) -> String {
        var word = input
        if word.count > 4 && word.hasSuffix("ies") {
            word = String(word.dropLast(3)) + "y"
        } else if word.count > 4 && ["ses", "xes", "zes", "ches", "shes"].contains(where: { word.hasSuffix($0) }) {
            word = String(word.dropLast(2))
        } else if word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") && !word.hasSuffix("us") && !word.hasSuffix("is") {
            word = String(word.dropLast())
        }
        var cut = false
        if word.count > 5 && word.hasSuffix("ing") {
            word = String(word.dropLast(3))
            cut = true
        } else if word.count > 4 && word.hasSuffix("ed") {
            word = String(word.dropLast(2))
            cut = true
        }
        if cut && word.count > 3, let last = word.last, word.dropLast().last == last, !"lsz".contains(last) {
            word = String(word.dropLast())
        }
        if word.count > 3 && word.hasSuffix("e") { word = String(word.dropLast()) }
        return word
    }

    private func titleKeywords(_ item: SignalItem) -> [String] {
        var title = item.title
        for separator in [" - ", " | "] {
            let suffix = separator + item.sourceName
            if title.hasSuffix(suffix) { title = String(title.dropLast(suffix.count)) }
        }
        return keywords(in: title)
    }

    /// Title words at full weight, words found only in the opening of the summary at less.
    private func vector(_ item: SignalItem) -> [String: Double] {
        var result: [String: Double] = [:]
        for term in titleKeywords(item) { result[term] = 1 }
        for term in keywords(in: String(item.summary.prefix(Self.summaryLimit))) where result[term] == nil {
            result[term] = Self.summaryFactor
        }
        return result
    }

    // MARK: Clustering

    private struct Draft {
        var members: [Int] = []
        /// Summed weight of each term over the members.
        var counts: [String: Double] = [:]
    }

    func cluster(_ items: [SignalItem], now: Date, trackedTerms: [String] = []) -> Clustering {
        let cutoff = now.addingTimeInterval(-window)
        let ordered = items
            .filter { $0.publishedAt >= cutoff }
            .sorted { (a: SignalItem, b: SignalItem) -> Bool in
                if a.publishedAt != b.publishedAt { return a.publishedAt < b.publishedAt }
                if a.id != b.id { return a.id < b.id }
                return a.title < b.title
            }
        var seenIDs = Set<String>()
        let unique = ordered.filter { seenIDs.insert($0.id).inserted }
        let words: [[String: Double]] = unique.map { vector($0) }

        var frequency: [String: Int] = [:]
        var documents = 0
        for (index, item) in unique.enumerated() where item.kind != .hazard {
            documents += 1
            for term in words[index].keys { frequency[term, default: 0] += 1 }
        }

        let tracked = Set(trackedTerms.flatMap { keywords(in: $0) })
        var damped = Self.generic
        // A tracked term that most items carry is the board's own subject and says little.
        for term in tracked where documents >= 6 && Double(frequency[term] ?? 0) > Double(documents) * 0.4 {
            damped.insert(term)
        }

        // Smoothed so that a handful of items still behaves like plain overlap.
        let size = Double(documents) + 10
        var weights: [String: Double] = [:]
        for (term, count) in frequency {
            let factor = damped.contains(term) ? Self.dampedFactor : 1
            weights[term] = log(size / (Double(count) + 0.5)) * factor
        }

        var drafts: [Draft] = []
        var index: [String: [Int]] = [:]
        var hazardDrafts = Set<Int>()

        for position in unique.indices {
            if unique[position].kind == .hazard {
                hazardDrafts.insert(drafts.count)
                drafts.append(Draft(members: [position]))
                continue
            }
            let vector = words[position]
            let terms = vector.keys.sorted()
            var candidates = Set<Int>()
            for term in terms where !damped.contains(term) {
                candidates.formUnion(index[term] ?? [])
            }
            var best: Int?
            var bestScore = 0.0
            for candidate in candidates.sorted() {
                let draft = drafts[candidate]
                let seed = words[draft.members[0]]
                var centroid: [String: Double] = [:]
                for (term, count) in draft.counts { centroid[term] = count / Double(draft.members.count) }
                let score = max(cosine(vector, seed, weights, damped), cosine(vector, centroid, weights, damped))
                if score > bestScore {
                    best = candidate
                    bestScore = score
                }
            }
            let target: Int
            if let best, bestScore >= threshold {
                target = best
            } else {
                target = drafts.count
                drafts.append(Draft())
            }
            drafts[target].members.append(position)
            for term in terms {
                if drafts[target].counts[term] == nil { index[term, default: []].append(target) }
                drafts[target].counts[term, default: 0] += vector[term] ?? 0
            }
        }

        var clusters: [StoryCluster] = []
        for (number, draft) in drafts.enumerated() {
            let isHazard = hazardDrafts.contains(number)
            let members = draft.members.map { unique[$0] }
            var counts = draft.counts
            if isHazard {
                counts = words[draft.members[0]]
            }
            let ranked = counts.keys.sorted { (a: String, b: String) -> Bool in
                let countA = counts[a] ?? 0
                let countB = counts[b] ?? 0
                if countA != countB { return countA > countB }
                let weightA = weights[a] ?? 0
                let weightB = weights[b] ?? 0
                if weightA != weightB { return weightA > weightB }
                return a < b
            }
            clusters.append(StoryCluster(items: Array(members.reversed()),
                                         keywords: Array(ranked.prefix(Self.maxKeywords)),
                                         seedID: members[0].id,
                                         isHazard: isHazard))
        }
        return Clustering(clusters: clusters, weights: weights, unseenWeight: log(size / 0.5))
    }

    /// IDF-weighted cosine. Zero unless two words are shared and at least one of them is specific.
    /// Terms are visited in sorted order so floating-point sums are the same on every run.
    private func cosine(_ a: [String: Double], _ b: [String: Double], _ weights: [String: Double], _ damped: Set<String>) -> Double {
        let shared = a.keys.filter { b[$0] != nil }.sorted()
        guard shared.count >= 2, shared.contains(where: { !damped.contains($0) }) else { return 0 }
        var dot = 0.0
        for term in shared {
            let weight = weights[term] ?? 0
            dot += weight * weight * (a[term] ?? 0) * (b[term] ?? 0)
        }
        let lengths = length(a, weights) * length(b, weights)
        return lengths > 0 ? dot / lengths : 0
    }

    private func length(_ vector: [String: Double], _ weights: [String: Double]) -> Double {
        var total = 0.0
        for term in vector.keys.sorted() {
            let value = (weights[term] ?? 0) * (vector[term] ?? 0)
            total += value * value
        }
        return total.squareRoot()
    }
}
