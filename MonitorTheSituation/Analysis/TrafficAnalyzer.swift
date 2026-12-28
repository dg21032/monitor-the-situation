import Foundation

struct TrafficFinding: Identifiable, Hashable, Sendable {
    var id: String
    var text: String
    var isUnusual = false
}

/// Turns counts into plain statements. Says "unusual" only against this phone's own earlier readings.
enum TrafficAnalyzer {
    static let neededReadings = 5

    static func findings(region: TrafficRegion, aircraft: [Aircraft]?, vessels: [Vessel], history: [TrafficReading],
                         transits: [DailyTransits] = [], now: Date = .now, calendar: Calendar = .current) -> [TrafficFinding] {
        var result: [TrafficFinding] = []
        if let crossing = transitFinding(transits) { result.append(crossing) }
        if let aircraft {
            result.append(aircraftFinding(aircraft.count, history: history, now: now, calendar: calendar))
            if let gps = gpsFinding(aircraft) { result.append(gps) }
        }
        result += vesselFindings(vessels, region: region)
        return result
    }

    /// Average of the latest seven days against the same week a year earlier.
    static func transitFinding(_ days: [DailyTransits]) -> TrafficFinding? {
        guard let last = days.last?.date, days.count >= 7 else { return nil }
        let week = days.suffix(7)
        let latest = Double(week.reduce(0) { $0 + $1.total }) / 7
        let yearAgo = last.addingTimeInterval(-365 * 86_400)
        let before = days.filter { (day: DailyTransits) -> Bool in
            abs(day.date.timeIntervalSince(yearAgo)) <= 15 * 86_400
        }
        let end = TrafficText.utcDay(last)
        let count = perDay(latest)
        guard before.count >= 20 else {
            return TrafficFinding(id: "transits", text: "\(count) ships a day crossed in the week to \(end).")
        }
        let usual = Double(before.reduce(0) { $0 + $1.total }) / Double(before.count)
        let isFar = latest <= usual * 0.6 || latest >= usual * 1.6
        return TrafficFinding(id: "transits", text: "\(count) ships a day crossed in the week to \(end). A year earlier it was \(perDay(usual)).",
                              isUnusual: isFar)
    }

    private static func perDay(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0)))
    }

    /// Middle value of earlier days' readings taken within three hours of this time of day.
    static func usual(_ value: KeyPath<TrafficReading, Int?>, in history: [TrafficReading],
                      now: Date, calendar: Calendar = .current) -> Int? {
        let hour = calendar.component(.hour, from: now)
        let counts = history.compactMap { (reading: TrafficReading) -> Int? in
            guard !calendar.isDate(reading.date, inSameDayAs: now) else { return nil }
            let gap = abs(calendar.component(.hour, from: reading.date) - hour)
            return min(gap, 24 - gap) <= 3 ? reading[keyPath: value] : nil
        }.sorted()
        guard counts.count >= neededReadings else { return nil }
        return counts[counts.count / 2]
    }

    private static func aircraftFinding(_ count: Int, history: [TrafficReading], now: Date, calendar: Calendar) -> TrafficFinding {
        let noun = count == 1 ? "1 plane in range" : "\(count) planes in range"
        guard let usual = usual(\.aircraft, in: history, now: now, calendar: calendar) else {
            return TrafficFinding(id: "aircraft", text: noun + ".")
        }
        let isFar = usual >= 10 && (Double(count) <= Double(usual) * 0.5 || Double(count) >= Double(usual) * 1.6)
        return TrafficFinding(id: "aircraft", text: "\(noun). Usually about \(usual) at this time of day.", isUnusual: isFar)
    }

    private static func gpsFinding(_ aircraft: [Aircraft]) -> TrafficFinding? {
        let airborne = aircraft.filter { !$0.isOnGround }
        let poor = airborne.filter(\.hasPoorGPS).count
        guard poor >= 3, Double(poor) >= Double(airborne.count) * 0.1 else { return nil }
        return TrafficFinding(id: "gps", text: "\(poor) of \(airborne.count) planes report unreliable GPS. That can mean jamming in the area.", isUnusual: true)
    }

    private static func vesselFindings(_ vessels: [Vessel], region: TrafficRegion) -> [TrafficFinding] {
        guard !vessels.isEmpty else { return [] }
        var result: [TrafficFinding] = []
        let tankers = vessels.filter { $0.kind == .tanker }
        let moving = vessels.filter(\.isMoving).count
        result.append(TrafficFinding(id: "vessels", text: "\(vessels.count) ships in range, \(moving) moving."))
        if !tankers.isEmpty {
            let movingTankers = tankers.filter(\.isMoving)
            let flow = flow(of: movingTankers, region: region)
            let noun = tankers.count == 1 ? "1 tanker" : "\(tankers.count) tankers"
            var text = "\(noun), \(movingTankers.count) moving"
            if flow.forward + flow.back > 0 {
                let names = region.runsNorthSouth ? ("north", "south") : ("east", "west")
                text += ": \(flow.forward) heading \(names.0), \(flow.back) \(names.1)"
            }
            result.append(TrafficFinding(id: "tankers", text: text + "."))
        }
        return result
    }

    /// Forward is east, or north where the passage runs north and south.
    static func flow(of vessels: [Vessel], region: TrafficRegion) -> (forward: Int, back: Int) {
        var forward = 0
        var back = 0
        for vessel in vessels {
            guard vessel.isMoving, let course = vessel.course else { continue }
            let radians = course * Double.pi / 180
            let part = region.runsNorthSouth ? cos(radians) : sin(radians)
            if part > 0.1 { forward += 1 } else if part < -0.1 { back += 1 }
        }
        return (forward, back)
    }
}
