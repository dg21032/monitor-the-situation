import Foundation

// Text and matching that the app and its widgets share. Nothing here draws.

enum Fmt {
    static func price(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(abs(value) < 1 ? 4 : 2)))
    }
    static func percent(_ value: Double) -> String { String(format: "%+.2f%%", value) }
    static func signed(_ value: Double) -> String {
        (value >= 0 ? "+" : "−") + abs(value).formatted(.number.precision(.fractionLength(2)))
    }
    static func money(_ value: Double, _ code: String = "USD") -> String { value.formatted(.currency(code: code)) }
    /// "now", "4m", "3h", "2d"
    static func age(_ date: Date, now: Date = .now) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(Int(seconds / 60))m"
        case ..<86400: return "\(Int(seconds / 3600))h"
        default: return "\(Int(seconds / 86400))d"
        }
    }
    static func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// How the world markets screen writes its figures.
enum WorldFormat {
    static func value(_ price: Double, symbol: String, isYield: Bool) -> String {
        if isYield { return String(format: "%.2f%%", price) }
        // Exchange rates near 1 need four places to show a move.
        if symbol.hasSuffix("=X"), abs(price) < 20 { return String(format: "%.4f", price) }
        return Fmt.price(price)
    }

    /// A yield's change in basis points. One point of yield is 100 basis points.
    static func basisPoints(_ change: Double) -> Double {
        let tenths = (change * 1000).rounded()
        return tenths == 0 ? 0 : tenths / 10
    }

    static func change(_ quote: Quote, isYield: Bool) -> String {
        guard isYield else { return Fmt.percent(quote.changePercent) }
        let points = basisPoints(quote.change)
        return points == 0 ? "0.0 bp" : String(format: "%+.1f bp", points)
    }

    /// The number whose sign picks the color, so a change shown as zero is not colored.
    static func direction(_ quote: Quote, isYield: Bool) -> Double {
        isYield ? basisPoints(quote.change) : quote.change
    }
}

extension Module {
    var trafficRegion: TrafficRegion { TrafficRegion.preset(config.query) ?? TrafficRegion.all[0] }
}

enum TrafficText {
    static func title(_ vessel: Vessel) -> String { vessel.name.isEmpty ? "Ship \(vessel.id)" : vessel.name }
    static func title(_ aircraft: Aircraft) -> String { aircraft.callsign.isEmpty ? "No callsign" : aircraft.callsign }

    static func identity(_ vessel: Vessel) -> String {
        var parts = [vessel.kind.label]
        if !vessel.flag.isEmpty { parts.append("\(vessel.flag) flag") }
        if let length = vessel.lengthMeters { parts.append("\(Int(length.rounded())) m long") }
        if let draught = vessel.draughtMeters {
            parts.append("draught \(draught.formatted(.number.precision(.fractionLength(1)))) m")
        }
        return parts.joined(separator: ", ")
    }

    static func movement(_ vessel: Vessel) -> String {
        var parts: [String] = []
        if !vessel.status.isEmpty { parts.append(vessel.status) }
        if let speed = vessel.speedKnots { parts.append("\(speed.formatted(.number.precision(.fractionLength(1)))) kn") }
        if vessel.isMoving, let course = vessel.course { parts.append(compass(course)) }
        parts.append(Fmt.age(vessel.seenAt))
        return parts.joined(separator: "  ")
    }

    static func movement(_ aircraft: Aircraft) -> String {
        var parts: [String] = []
        if aircraft.isOnGround {
            parts.append("On the ground")
        } else if let altitude = aircraft.altitudeFeet {
            parts.append("\(Int(altitude).formatted()) ft")
        }
        if let speed = aircraft.speedKnots { parts.append("\(Int(speed.rounded())) kn") }
        if let track = aircraft.track { parts.append(compass(track)) }
        return parts.joined(separator: "  ")
    }

    static func compass(_ degrees: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let turn = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return names[Int((turn / 45).rounded()) % 8]
    }

    /// Transit days are UTC days.
    static func utcDay(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return date.formatted(style)
    }
}

/// Finds stories about a topic by whole words.
enum TermMatch {
    /// Splits "a OR b" into lowercase terms.
    static func terms(in query: String) -> [String] {
        query.components(separatedBy: " OR ")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"")).lowercased() }
            .filter { !$0.isEmpty }
    }

    /// True when every word of any term appears in the title or summary.
    static func matches(_ item: SignalItem, _ terms: [String]) -> Bool {
        let text = (item.title + " " + item.summary).lowercased()
        let words = Set(text.split { !($0.isLetter || $0.isNumber) }.map(String.init))
        return terms.contains { term in
            let parts = term.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
            let long = parts.filter { $0.count > 2 }
            let needed = long.isEmpty ? parts : long
            return !needed.isEmpty && needed.allSatisfy { part in words.contains { isForm($0, of: part) } }
        }
    }

    /// Whole words only, so "war" does not match "software". Longer words may end differently: Iran, Iranian.
    private static func isForm(_ word: String, of part: String) -> Bool {
        if word == part || word == part + "s" { return true }
        return part.count >= 4 && word.hasPrefix(part) && word.count <= part.count + 3
    }
}
