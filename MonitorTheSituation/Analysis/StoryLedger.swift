import Foundation

/// Keeps one thread per story as reports arrive.
enum StoryLedger {
    private static let pointLimit = 120
    private static let outletLimit = 60
    private static let titleLimit = 20
    private static let itemLimit = 120
    private static let threadLimit = 60
    private static let lifetime: TimeInterval = 14 * 86_400

    static func update(_ threads: [StoryThread], with report: SitRep, items: [SignalItem]) -> [StoryThread] {
        var result = threads
        var itemsByID: [String: SignalItem] = [:]
        for item in items { itemsByID[item.id] = item }
        let matches = match(report.developments, threads)

        for (number, development) in report.developments.enumerated() {
            let index: Int
            if let found = matches[number] {
                index = found
            } else {
                index = result.count
                result.append(StoryThread(id: development.id, aliases: [], firstSeenAt: report.createdAt,
                                          lastSeenAt: report.createdAt, points: [], outlets: [], titles: [], itemIDs: []))
            }
            // An alias names one thread only, so a story that split off again takes its old id with it.
            for other in result.indices where other != index && result[other].id != development.id {
                result[other].aliases.removeAll { $0 == development.id }
            }
            let found = development.itemIDs.compactMap { itemsByID[$0] }
            apply(development, at: report.createdAt, items: found, to: &result[index])
        }

        let cutoff = report.createdAt.addingTimeInterval(-lifetime)
        let kept = result.filter { $0.lastSeenAt >= cutoff }.sorted { (a: StoryThread, b: StoryThread) -> Bool in
            a.lastSeenAt != b.lastSeenAt ? a.lastSeenAt > b.lastSeenAt : a.id < b.id
        }
        return Array(kept.prefix(threadLimit))
    }

    /// `reports` as stored, newest first.
    static func replay(_ reports: [SitRep], items: [SignalItem]) -> [StoryThread] {
        var threads: [StoryThread] = []
        for report in reports.reversed() {
            threads = update(threads, with: report, items: items)
        }
        return threads
    }

    /// Development index to thread index. Each thread is used once.
    private static func match(_ developments: [Development], _ threads: [StoryThread]) -> [Int: Int] {
        var result: [Int: Int] = [:]
        var used = Set<Int>()
        // A thread's own id goes first, so no second thread is ever started under it.
        for (number, development) in developments.enumerated() {
            if let index = threads.firstIndex(where: { $0.id == development.id }), !used.contains(index) {
                result[number] = index
                used.insert(index)
            }
        }
        for (number, development) in developments.enumerated() where result[number] == nil {
            let free = threads.indices.first { !used.contains($0) && threads[$0].aliases.contains(development.id) }
            if let index = free {
                result[number] = index
                used.insert(index)
            }
        }

        struct Pair {
            var overlap: Double
            var development: Int
            var thread: Int
        }
        var pairs: [Pair] = []
        for (number, development) in developments.enumerated() where result[number] == nil {
            let ids = Set(development.itemIDs)
            for (index, thread) in threads.enumerated() where !used.contains(index) {
                let smaller = min(ids.count, thread.itemIDs.count)
                if smaller == 0 { continue }
                let overlap = Double(ids.intersection(thread.itemIDs).count) / Double(smaller)
                if overlap >= 0.5 { pairs.append(Pair(overlap: overlap, development: number, thread: index)) }
            }
        }
        pairs.sort { (a: Pair, b: Pair) -> Bool in
            if a.overlap != b.overlap { return a.overlap > b.overlap }
            if a.development != b.development { return a.development < b.development }
            return a.thread < b.thread
        }
        for pair in pairs where result[pair.development] == nil && !used.contains(pair.thread) {
            result[pair.development] = pair.thread
            used.insert(pair.thread)
        }
        return result
    }

    private static func apply(_ development: Development, at date: Date, items: [SignalItem],
                              to thread: inout StoryThread) {
        if !thread.aliases.contains(development.id) { thread.aliases.append(development.id) }
        thread.lastSeenAt = date

        let outletCount = development.sourceNames.count
        let last = thread.points.last
        if last == nil || last?.outletCount != outletCount || last?.status != development.status {
            thread.points.append(StoryPoint(date: date, outletCount: outletCount, status: development.status))
            // The first point stays: it says how the story started.
            if thread.points.count > pointLimit { thread.points.remove(at: 1) }
        }

        thread.outlets = outlets(thread.outlets, adding: items)

        if !thread.titles.contains(where: { $0.text == development.title }) {
            thread.titles.append(StoryTitle(date: date, text: development.title))
            if thread.titles.count > titleLimit { thread.titles.remove(at: 1) }
        }

        var known = Set(thread.itemIDs)
        let dates = Dictionary(items.map { ($0.id, $0.publishedAt) }, uniquingKeysWith: { first, _ in first })
        let oldestFirst = development.itemIDs.sorted { (a: String, b: String) -> Bool in
            let x = dates[a] ?? .distantPast
            let y = dates[b] ?? .distantPast
            return x != y ? x < y : a < b
        }
        for id in oldestFirst where known.insert(id).inserted {
            thread.itemIDs.append(id)
        }
        thread.itemIDs = Array(thread.itemIDs.suffix(itemLimit))
    }

    /// One entry per publisher, holding its earliest item.
    private static func outlets(_ known: [StoryOutlet], adding items: [SignalItem]) -> [StoryOutlet] {
        var byKey: [String: StoryOutlet] = [:]
        for outlet in known { byKey[RulesAnalyzer.outletKey(outlet.name)] = outlet }
        for item in items {
            let key = RulesAnalyzer.outletKey(item.sourceName)
            if let held = byKey[key], held.publishedAt <= item.publishedAt { continue }
            byKey[key] = StoryOutlet(name: item.sourceName, title: item.title, url: item.url,
                                     publishedAt: item.publishedAt)
        }
        let earliestFirst = byKey.values.sorted { (a: StoryOutlet, b: StoryOutlet) -> Bool in
            a.publishedAt != b.publishedAt ? a.publishedAt < b.publishedAt : a.name < b.name
        }
        return Array(earliestFirst.prefix(outletLimit))
    }
}
