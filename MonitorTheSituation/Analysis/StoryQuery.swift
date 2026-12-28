import Foundation

/// The queries suggested for a board that follows one story.
struct StoryQuery: Equatable, Sendable {
    /// News search.
    var search: String
    /// Coverage volume, media and tracked terms, which match strictly.
    var subject: String

    static func suggest(title: String, titles: [String]) -> StoryQuery {
        let lead = segments(title)
        let heads = (titles.isEmpty ? [title] : titles).map { segments($0) }

        var forms: [String: String] = [:]
        var positions: [String: Int] = [:]
        for (index, word) in lead.flatMap({ $0 }).enumerated() {
            guard let key = word.key, positions[key] == nil else { continue }
            positions[key] = index
            forms[key] = word.text
        }

        var counts: [String: Int] = [:]
        for head in heads {
            var seen = Set<String>()
            for word in head.flatMap({ $0 }) {
                guard let key = word.key else { continue }
                seen.insert(key)
                if forms[key] == nil { forms[key] = word.text }
            }
            for key in seen { counts[key, default: 0] += 1 }
        }
        let ranked = counts.keys.sorted { (a: String, b: String) -> Bool in
            let countA = counts[a] ?? 0
            let countB = counts[b] ?? 0
            if countA != countB { return countA > countB }
            let positionA = positions[a] ?? Int.max
            let positionB = positions[b] ?? Int.max
            if positionA != positionB { return positionA < positionB }
            return a < b
        }

        var subject: [String] = []
        var used = Set<String>()
        var extra = 2
        if let phrase = sharedPhrase(lead: lead, heads: heads) {
            subject = phrase.map(\.text)
            used = Set(phrase.compactMap(\.key))
            extra = 1
        } else if let key = ranked.first(where: { !StoryClusterer.isGeneric($0) }) ?? ranked.first, let form = forms[key] {
            subject = [form]
            used = [key]
        }
        let more: [String] = ranked.filter { !used.contains($0) }.prefix(extra).compactMap { forms[$0] }

        let fallback = lead.flatMap { $0 }.map(\.text).joined(separator: " ")
        let search = (subject + more).joined(separator: " ")
        let joined = subject.joined(separator: " ")
        return StoryQuery(search: search.isEmpty ? fallback : search, subject: joined.isEmpty ? fallback : joined)
    }

    // MARK: Words

    private struct Word {
        var text: String
        /// Nil for stopwords, short words and numbers.
        var key: String?
        var match: String { key ?? text.lowercased() }
    }

    private struct Phrase {
        var words: [Word]
        var count: Int
        var position: Int
    }

    private static let quotes = "\"'\u{2018}\u{2019}\u{201C}\u{201D}\u{AB}\u{BB}"
    private static let edges = CharacterSet(charactersIn: quotes + ".,:;!?()[]{}-\u{2013}\u{2014}|\u{2026}")
    private static let breaks = ",:;!?)]\u{2014}|"

    /// Original words, split where punctuation ends a clause so that no phrase runs across it.
    private static func segments(_ text: String) -> [[Word]] {
        let clusterer = StoryClusterer()
        var result: [[Word]] = []
        var current: [Word] = []

        func close() {
            if !current.isEmpty { result.append(current) }
            current = []
        }

        for piece in text.split(whereSeparator: { (c: Character) -> Bool in c.isWhitespace }) {
            let raw = String(piece)
            var word = raw.trimmingCharacters(in: edges)
            for suffix in ["'s", "\u{2019}s", "'S", "\u{2019}S"] where word.hasSuffix(suffix) {
                word = String(word.dropLast(2))
                break
            }
            word = word.trimmingCharacters(in: CharacterSet(charactersIn: quotes))
            // Keep the last dot of an abbreviation such as U.S.
            if word.contains(".") && raw.contains(word + ".") { word += "." }

            if raw.hasPrefix("(") || raw.hasPrefix("[") { close() }
            if word.lowercased() == "or" {
                close()
                continue
            }
            if !word.isEmpty {
                let keys = clusterer.keywords(in: word)
                let isWord = !keys.isEmpty && word.contains(where: { $0.isLetter })
                current.append(Word(text: word, key: isWord ? keys.joined(separator: "-") : nil))
            }

            var tail = Substring(raw)
            while let last = tail.last, quotes.contains(last) { tail = tail.dropLast() }
            var ends = word.isEmpty
            if let last = tail.last {
                if breaks.contains(last) { ends = true }
                if last == "." && !tail.dropLast().contains(".") { ends = true }
            }
            if ends { close() }
        }
        close()
        return result
    }

    /// Runs of 2 to 4 words that start and end on a keyword and have one word that is not generic.
    private static func windows(_ segments: [[Word]]) -> [(match: String, words: [Word], position: Int)] {
        var result: [(match: String, words: [Word], position: Int)] = []
        var offset = 0
        for segment in segments {
            for start in segment.indices {
                for length in 2...4 where start + length <= segment.count {
                    let words = Array(segment[start..<(start + length)])
                    guard words.first?.key != nil, words.last?.key != nil,
                          words.compactMap(\.key).contains(where: { !StoryClusterer.isGeneric($0) }) else { continue }
                    let match = words.map(\.match).joined(separator: " ")
                    result.append((match: match, words: words, position: offset + start))
                }
            }
            offset += segment.count
        }
        return result
    }

    /// The longest phrase in at least two headlines and half of them. Then the most used, then the earliest in the lead.
    private static func sharedPhrase(lead: [[Word]], heads: [[[Word]]]) -> [Word]? {
        var phrases: [String: Phrase] = [:]
        for head in heads {
            var seen = Set<String>()
            for window in windows(head) where seen.insert(window.match).inserted {
                phrases[window.match, default: Phrase(words: window.words, count: 0, position: Int.max)].count += 1
            }
        }
        // The lead headline decides position and spelling.
        for window in windows(lead) where phrases[window.match]?.position == Int.max {
            phrases[window.match]?.position = window.position
            phrases[window.match]?.words = window.words
        }
        let shared = phrases.filter { $0.value.count >= 2 && $0.value.count * 2 >= heads.count }
        let best = shared.min { (a: (key: String, value: Phrase), b: (key: String, value: Phrase)) -> Bool in
            if a.value.words.count != b.value.words.count { return a.value.words.count > b.value.words.count }
            if a.value.count != b.value.count { return a.value.count > b.value.count }
            if a.value.position != b.value.position { return a.value.position < b.value.position }
            return a.key < b.key
        }
        return best?.value.words
    }
}
