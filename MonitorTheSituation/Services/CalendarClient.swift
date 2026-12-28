import Foundation

/// US release schedules from BLS and BEA, and Federal Reserve events. No keys.
struct CalendarClient: CalendarProviding {
    var http: HTTP = .shared

    private static let blsFeed = "https://www.bls.gov/schedule/news_release/bls.ics"
    private static let beaFeed = "https://apps.bea.gov/API/signup/release_dates.json"
    private static let fedFeed = "https://www.federalreserve.gov/json/calendar.json"
    private static let blsPage = "https://www.bls.gov/schedule/news_release/"
    private static let beaPage = "https://www.bea.gov/news/schedule"
    private static let fedPage = "https://www.federalreserve.gov/newsevents/calendar.htm"
    /// BLS refuses clients it does not recognize.
    private static let blsHeaders = ["User-Agent": "MonitorTheSituation/1.0 (+https://github.com/dg21032/monitor-the-situation)"]

    func events(from start: Date, to end: Date) async throws -> [EconomicEvent] {
        async let bls = load(CalendarClient.blsFeed, headers: CalendarClient.blsHeaders) { data in
            try CalendarClient.decodeBLS(data)
        }
        async let bea = load(CalendarClient.beaFeed) { data in
            try CalendarClient.decodeBEA(data)
        }
        async let fed = load(CalendarClient.fedFeed) { data in
            try CalendarClient.decodeFed(data)
        }
        let results = await [bls, bea, fed]
        try Task.checkCancellation()
        return try CalendarClient.combine(results, from: start, to: end)
    }

    private func load(_ address: String,
                      headers: [String: String] = [:],
                      decode: @Sendable (Data) throws -> [EconomicEvent]) async -> Result<[EconomicEvent], Error> {
        guard let url = URL(string: address) else { return .failure(ServiceError.badURL) }
        do {
            let data = try await http.data(url, headers: headers)
            return .success(try decode(data))
        } catch {
            return .failure(error)
        }
    }

    /// Throws only when every source failed. Keeps the window, drops repeats, oldest first.
    static func combine(_ results: [Result<[EconomicEvent], Error>], from start: Date, to end: Date) throws -> [EconomicEvent] {
        var all: [EconomicEvent] = []
        var failure: Error?
        var succeeded = false
        for result in results {
            switch result {
            case .success(let loaded):
                all += loaded
                succeeded = true
            case .failure(let error):
                failure = error
            }
        }
        if !succeeded, let failure { throw failure }

        var seen = Set<String>()
        var kept: [EconomicEvent] = []
        // Timed entries first, so they win over a repeat that has only a day.
        let ordered = all.filter { $0.hasTime } + all.filter { !$0.hasTime }
        for event in ordered where event.date >= start && event.date <= end {
            let key = "\(event.source)|\(event.title.lowercased())|\(dayKey(event.date))"
            if seen.insert(key).inserted { kept.append(event) }
        }
        return kept.sorted { (a: EconomicEvent, b: EconomicEvent) -> Bool in
            if a.date != b.date { return a.date < b.date }
            if a.importance != b.importance { return a.importance > b.importance }
            return a.title < b.title
        }
    }

    // MARK: - BLS

    static func decodeBLS(_ data: Data) throws -> [EconomicEvent] {
        guard let text = String(data: withoutBOM(data), encoding: .utf8), text.contains("BEGIN:VCALENDAR") else {
            throw ServiceError.decoding
        }
        var events: [EconomicEvent] = []
        var fields: [String: ICSProperty]?
        for line in unfold(text) {
            if line == "BEGIN:VEVENT" {
                fields = [:]
            } else if line == "END:VEVENT" {
                if let found = fields, let event = blsEvent(found) { events.append(event) }
                fields = nil
            } else if fields != nil, let property = ICSProperty(line: line) {
                fields?[property.name] = property
            }
        }
        if events.isEmpty { throw ServiceError.noData }
        return events
    }

    /// Joins folded lines: a line that starts with a space or tab continues the one before.
    static func unfold(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n ", with: "")
            .replacingOccurrences(of: "\n\t", with: "")
            .components(separatedBy: "\n")
    }

    static func unescape(_ value: String) -> String {
        var result = ""
        var escaped = false
        for character in value {
            if escaped {
                result.append(character == "n" || character == "N" ? " " : character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                result.append(character)
            }
        }
        return result
    }

    private static func blsEvent(_ fields: [String: ICSProperty]) -> EconomicEvent? {
        guard let summary = fields["SUMMARY"], let start = fields["DTSTART"],
              let moment = icsDate(start) else { return nil }
        let title = unescape(summary.value).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !isLocal(title) else { return nil }
        let link = fields["URL"].flatMap { URL(string: $0.value) } ?? URL(string: blsPage)
        return event(title: title, source: "BLS", date: moment.date, hasTime: moment.hasTime, url: link)
    }

    private static func icsDate(_ property: ICSProperty) -> (date: Date, hasTime: Bool)? {
        var value = property.value.trimmingCharacters(in: .whitespaces)
        var zone = eastern
        if value.hasSuffix("Z") {
            value.removeLast()
            zone = TimeZone(secondsFromGMT: 0) ?? eastern
        } else if let id = property.parameters["TZID"], id != "US-Eastern", let named = TimeZone(identifier: id) {
            zone = named
        }
        let parts = value.split(separator: "T").map(String.init)
        guard let day = parts.first, day.count == 8,
              let year = Int(day.prefix(4)),
              let month = Int(day.dropFirst(4).prefix(2)),
              let number = Int(day.suffix(2)) else { return nil }
        if parts.count > 1, parts[1].count >= 4,
           let hour = Int(parts[1].prefix(2)), let minute = Int(parts[1].dropFirst(2).prefix(2)) {
            return makeDate(year, month, number, hour, minute, zone: zone).map { (date: $0, hasTime: true) }
        }
        return makeDate(year, month, number, 12, 0, zone: eastern).map { (date: $0, hasTime: false) }
    }

    // MARK: - BEA

    static func decodeBEA(_ data: Data) throws -> [EconomicEvent] {
        guard let object = (try? JSONSerialization.jsonObject(with: withoutBOM(data))) as? [String: Any] else {
            throw ServiceError.decoding
        }
        let formatter = ISO8601DateFormatter()
        var events: [EconomicEvent] = []
        for (name, value) in object {
            // "file_last_updated" is a plain string beside the releases.
            guard let release = value as? [String: Any],
                  let dates = release["release_dates"] as? [String],
                  !isLocal(name) else { continue }
            for text in dates {
                guard let date = formatter.date(from: text) else { continue }
                events.append(event(title: name, source: "BEA", date: date, hasTime: true, url: URL(string: beaPage)))
            }
        }
        if events.isEmpty { throw ServiceError.noData }
        return events
    }

    // MARK: - Federal Reserve

    static func decodeFed(_ data: Data) throws -> [EconomicEvent] {
        let json = try? JSONSerialization.jsonObject(with: withoutBOM(data))
        let wrapped = (json as? [String: Any])?["events"] as? [Any]
        guard let list = (json as? [Any]) ?? wrapped else { throw ServiceError.decoding }

        var events: [EconomicEvent] = []
        var meetings: [EconomicEvent] = []
        for element in list {
            guard let entry = element as? [String: Any] else { continue }
            let title = HTMLText.plain(entry["title"] as? String ?? "")
            let type = entry["type"] as? String ?? ""
            guard keepsFed(title: title, type: type) else { continue }
            let month = (entry["month"] as? String ?? "").split(separator: "-").compactMap { Int($0) }
            guard month.count == 2 else { continue }
            let time = fedTime(entry["time"] as? String ?? "")
            let link = (entry["link"] as? String).flatMap { fedLink($0) } ?? URL(string: fedPage)
            let isMeeting = type == "FOMC" && title.lowercased().contains("meeting")
                && !title.lowercased().contains("minutes")
            for day in fedDays(entry["days"] as? String ?? "") {
                guard let date = makeDate(month[0], month[1], day, time?.hour ?? 12, time?.minute ?? 0, zone: eastern) else { continue }
                let made = event(title: title, source: "Federal Reserve", date: date, hasTime: time != nil, url: link)
                if isMeeting {
                    meetings.append(made)
                } else {
                    events.append(made)
                }
            }
        }
        events += mergeMeetings(meetings)
        if events.isEmpty { throw ServiceError.noData }
        return events
    }

    static func keepsFed(title: String, type: String) -> Bool {
        if title.isEmpty { return false }
        if type == "FOMC" { return true }
        let lower = title.lowercased()
        if lower.contains("beige book") { return true }
        let kind = type.lowercased() + " " + lower
        guard kind.contains("speech") || kind.contains("speeches") || kind.contains("testimony") else { return false }
        let others = lower.replacingOccurrences(of: "vice[ -]chair(man)?", with: "", options: .regularExpression)
        return others.range(of: "\\bchair(man)?\\b", options: .regularExpression) != nil
    }

    /// "9" or "3, 10, 17"
    static func fedDays(_ text: String) -> [Int] {
        text.components(separatedBy: CharacterSet.decimalDigits.inverted)
            .compactMap { Int($0) }
            .filter { (1...31).contains($0) }
    }

    /// "2:00 p.m." Nil when empty or unreadable.
    static func fedTime(_ text: String) -> (hour: Int, minute: Int)? {
        let lower = text.lowercased().replacingOccurrences(of: ".", with: "")
        guard let range = lower.range(of: "\\d{1,2}(:\\d{2})?\\s*(am|pm|noon)", options: .regularExpression) else {
            return lower.trimmingCharacters(in: .whitespaces) == "noon" ? (hour: 12, minute: 0) : nil
        }
        let found = String(lower[range])
        let numbers = found.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }
        guard let first = numbers.first, (1...12).contains(first) else { return nil }
        let minute = numbers.count > 1 ? numbers[1] : 0
        guard minute < 60 else { return nil }
        var hour = first % 12
        if found.hasSuffix("pm") || found.hasSuffix("noon") { hour += 12 }
        return (hour: hour, minute: minute)
    }

    /// A meeting listed on consecutive days is one event on the last day, when the statement comes.
    private static func mergeMeetings(_ meetings: [EconomicEvent]) -> [EconomicEvent] {
        var merged: [EconomicEvent] = []
        for meeting in meetings.sorted(by: { $0.date < $1.date }) {
            if let index = merged.lastIndex(where: { $0.title == meeting.title }),
               meeting.date.timeIntervalSince(merged[index].date) < 1.9 * 86_400 {
                merged[index] = meeting
            } else {
                merged.append(meeting)
            }
        }
        return merged
    }

    private static func fedLink(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let base = URL(string: "https://www.federalreserve.gov/"),
              let url = URL(string: trimmed, relativeTo: base)?.absoluteURL,
              url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }

    // MARK: - Shared

    /// State, county and metro area releases.
    static func isLocal(_ title: String) -> Bool {
        let text = title.lowercased()
            .replacingOccurrences(of: "united states", with: "")
            .replacingOccurrences(of: "state and local", with: "")
        let pattern = "\\b(state|states|county|counties|metro|metropolitan|msa|regional|puerto rico|guam|american samoa|virgin islands|mariana)\\b"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    /// `title` is the official one.
    static func importance(of title: String) -> EconomicEvent.Importance {
        let text = title.lowercased()
        if text.contains("minutes") && text.contains("fomc") { return .medium }
        if text.contains("fomc") && (text.contains("statement") || text.contains("meeting") || text.contains("press conference")) {
            return .high
        }
        let isGDP = (text.hasPrefix("gross domestic product") || text.hasPrefix("gdp")) && !text.contains("by industry")
        if text == "employment situation" || text.hasPrefix("consumer price index") || isGDP
            || text.hasPrefix("personal income and outlays") {
            return .high
        }
        let medium = ["producer price index", "job openings", "employment cost index", "international trade",
                      "real earnings", "beige book", "corporate profits"]
        return medium.contains { text.contains($0) } ? .medium : .low
    }

    static func displayName(of title: String) -> String {
        switch title.lowercased() {
        case "employment situation": "Jobs report (Employment Situation)"
        case "consumer price index": "CPI inflation (Consumer Price Index)"
        case "producer price index": "Wholesale inflation (Producer Price Index)"
        case "personal income and outlays": "PCE inflation (Personal Income and Outlays)"
        case "job openings and labor turnover survey": "Job openings (JOLTS)"
        case "fomc meeting": "Fed rate decision (FOMC meeting)"
        default: title
        }
    }

    private static func event(title: String, source: String, date: Date, hasTime: Bool, url: URL?) -> EconomicEvent {
        let name = displayName(of: title)
        return EconomicEvent(id: "\(source)|\(name)|\(Int(date.timeIntervalSince1970))", title: name, source: source,
                             date: date, hasTime: hasTime, importance: importance(of: title), url: url)
    }

    static var eastern: TimeZone { TimeZone(identifier: "America/New_York") ?? .gmt }

    /// The calendar day in Eastern time, where every source publishes.
    static func dayKey(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = eastern
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    private static func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, zone: TimeZone) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        // Calendar rolls 31 April over to 1 May; such an entry is dropped instead.
        guard let date = calendar.date(from: parts), calendar.component(.day, from: date) == day else { return nil }
        return date
    }

    private static func withoutBOM(_ data: Data) -> Data {
        data.starts(with: [0xEF, 0xBB, 0xBF]) ? Data(data.dropFirst(3)) : data
    }
}

/// One iCalendar content line: NAME;PARAM=value:VALUE
private struct ICSProperty {
    var name: String
    var parameters: [String: String]
    var value: String

    init?(line: String) {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        var head = line[..<colon].split(separator: ";").map(String.init)
        guard !head.isEmpty else { return nil }
        name = head.removeFirst().uppercased()
        var found: [String: String] = [:]
        for part in head {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 { found[pair[0].uppercased()] = pair[1].replacingOccurrences(of: "\"", with: "") }
        }
        parameters = found
        value = String(line[line.index(after: colon)...])
    }
}
