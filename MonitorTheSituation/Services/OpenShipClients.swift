import Foundation

/// Which open ship feeds are switched off, read from this project's main branch. If a source has to go, everyone's app
/// stops asking it within an hour, without an update.
actor SourceSwitch {
    static let shared = SourceSwitch()

    struct Settings: Decodable, Equatable {
        /// Region IDs whose ship positions are hidden.
        var hiddenShips: [String]?
        /// Passages whose daily counts are hidden.
        var hiddenCounts: [String]?
    }

    private static let url = URL(string: "https://raw.githubusercontent.com/dg21032/monitor-the-situation/main/config/sources.json")!
    private var settings = Settings()
    private var checkedAt: Date?

    func current(http: HTTP) async -> Settings {
        if let checkedAt, Date.now.timeIntervalSince(checkedAt) < 3600 { return settings }
        checkedAt = .now
        if let data = try? await http.data(Self.url, timeout: 5), let found = try? JSONDecoder().decode(Settings.self, from: data) {
            settings = found
        }
        return settings
    }
}

/// Ship positions for the App Store edition, from sources that allow commercial use with credit.
/// Regions that neither covers have planes only.
struct OpenVesselClient: VesselProviding {
    var http: HTTP = .shared

    func vessels(in region: TrafficRegion) async throws -> VesselReport {
        guard Self.covers(region) else { throw ShipsUnavailable() }
        let hidden = await SourceSwitch.shared.current(http: http).hiddenShips ?? []
        if hidden.contains(region.id) { throw ShipsUnavailable() }
        if region.id == "baltic" { return try await FinnishShips.shared.report(region, http: http) }
        let path = region.id == "hormuz" ? "ships?limit=5000" : "bab/ships"
        guard let url = URL(string: "https://hormuz.data-tracking.net/api/" + path) else { throw ServiceError.badURL }
        return try GulfTracker.ships(try await http.data(url, headers: ["User-Agent": VesselClient.userAgent]), in: region)
    }

    static func covers(_ region: TrafficRegion) -> Bool { ["hormuz", "bab-el-mandeb", "baltic"].contains(region.id) }
}

/// No open source has ships here, or it is switched off.
struct ShipsUnavailable: Error {}

/// Daily crossings of Hormuz for the App Store edition.
struct OpenTransitClient: TransitProviding {
    var http: HTTP = .shared

    func transits(passage: String) async throws -> [DailyTransits] {
        guard passage == "hormuz", let url = URL(string: "https://hormuz.data-tracking.net/api/crossings/daily/by_cat?days=30") else {
            throw ServiceError.noData
        }
        let hidden = await SourceSwitch.shared.current(http: http).hiddenCounts ?? []
        if hidden.contains(passage) { throw ServiceError.noData }
        return try GulfTracker.crossings(try await http.data(url, headers: ["User-Agent": VesselClient.userAgent]))
    }
}

/// hormuz.data-tracking.net, CC BY 4.0. It collects positions every 30 minutes and asks not to be polled faster.
enum GulfTracker {
    static let credit = "Ships: hormuz.data-tracking.net (CC BY 4.0), updated every 30 minutes."

    private struct Lossy<Row: Decodable>: Decodable {
        var value: Row?
        init(from decoder: Decoder) throws { value = try? Row(from: decoder) }
    }

    private struct Ship: Decodable {
        var id: String
        var radioID: String?
        var name: String?
        var latitude: Double
        var longitude: Double
        var speed: Double?
        var course: Double?
        var destination: String?
        var draught: Double?
        var length: Double?
        var flag: String?
        var category: String?
        var timestamp: String?

        private enum Keys: String, CodingKey {
            case mmsi, name, latitude, longitude, speed, course, destination, draught, length, flag, timestamp
            case radioID = "ais_mmsi"
            case category = "ship_category"
        }

        init(from decoder: Decoder) throws {
            let row = try decoder.container(keyedBy: Keys.self)
            // Both numbers come as text.
            id = try row.decode(String.self, forKey: .mmsi)
            latitude = try row.decode(Double.self, forKey: .latitude)
            longitude = try row.decode(Double.self, forKey: .longitude)
            radioID = try? row.decode(String.self, forKey: .radioID)
            name = try? row.decode(String.self, forKey: .name)
            speed = try? row.decode(Double.self, forKey: .speed)
            course = try? row.decode(Double.self, forKey: .course)
            destination = try? row.decode(String.self, forKey: .destination)
            draught = try? row.decode(Double.self, forKey: .draught)
            length = try? row.decode(Double.self, forKey: .length)
            flag = try? row.decode(String.self, forKey: .flag)
            category = try? row.decode(String.self, forKey: .category)
            timestamp = try? row.decode(String.self, forKey: .timestamp)
        }
    }

    static func ships(_ data: Data, in region: TrafficRegion, now: Date = .now) throws -> VesselReport {
        guard let rows = try? JSONDecoder().decode([Lossy<Ship>].self, from: data) else { throw ServiceError.decoding }
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let vessels = rows.compactMap { (row: Lossy<Ship>) -> Vessel? in
            guard let ship = row.value, region.contains(latitude: ship.latitude, longitude: ship.longitude) else { return nil }
            let stamp = ship.timestamp ?? ""
            guard let seenAt = plain.date(from: stamp) ?? fractional.date(from: stamp),
                  now.timeIntervalSince(seenAt) < 6 * 3600 else { return nil }
            let destination = VesselClient.clean(ship.destination)
            return Vessel(id: ship.radioID ?? "site-\(ship.id)", name: VesselClient.clean(ship.name), kind: kind(ship.category),
                          latitude: ship.latitude, longitude: ship.longitude,
                          speedKnots: ship.speed.flatMap { $0 < 102.3 ? $0 : nil },
                          course: ship.course.flatMap { $0 < 360 ? $0 : nil },
                          destination: destination.uppercased().hasPrefix("CLASS ") ? "" : destination,
                          // The longest ship afloat is about 400 meters.
                          lengthMeters: ship.length.flatMap { $0 > 0 && $0 <= 420 ? $0 : nil },
                          draughtMeters: ship.draught.flatMap { $0 > 0 ? $0 : nil },
                          flag: VesselClient.flag(ship.flag), status: "", seenAt: min(seenAt, now))
        }
        return VesselReport(vessels: vessels, credits: [credit], interval: 30 * 60)
    }

    private struct Count: Decodable {
        var day: String
        var direction: String
        var ship_category: String
        var count: Int
    }

    /// Cargo ships and tankers that finished crossing, by UTC day. Today is left out until it's over.
    static func crossings(_ data: Data, now: Date = .now) throws -> [DailyTransits] {
        guard let rows = try? JSONDecoder().decode([Lossy<Count>].self, from: data) else { throw ServiceError.decoding }
        var days: [Date: DailyTransits] = [:]
        for case let row? in rows.map(\.value) where row.direction != "in_strait" {
            guard let date = try? Date(row.day, strategy: .iso8601.year().month().day()), now.timeIntervalSince(date) >= 86_400 else { continue }
            let kind = kind(row.ship_category)
            var day = days[date] ?? DailyTransits(date: date, total: 0, tankers: 0)
            if kind == .tanker || kind == .cargo { day.total += row.count }
            if kind == .tanker { day.tankers += row.count }
            days[date] = day
        }
        guard !days.isEmpty else { throw ServiceError.decoding }
        return days.values.sorted { $0.date < $1.date }
    }

    static func kind(_ category: String?) -> VesselKind {
        let text = (category ?? "").lowercased()
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        if text.isEmpty || text == "unknown" { return .unknown }
        if has("bunkering", "water tanker", "supply", "offshore", "tug", "towing", "service", "handling", "crew", "tender", "utility",
               "fire", "navigation", "landing craft") { return .service }
        if has("tanker") { return .tanker }
        if has("passenger", "hsc") { return .passenger }
        if has("carrier", "cargo", "container", "reefer", "ro-ro") { return .cargo }
        if has("yacht", "sailing", "pleasure") { return .pleasure }
        if has("fishing") { return .fishing }
        return .other
    }
}

/// Fintraffic's open AIS feed around Finland, CC BY 4.0. Names and types come from a second list, kept for an hour.
actor FinnishShips {
    static let shared = FinnishShips()
    static let credit = "Ships: Fintraffic / digitraffic.fi (CC BY 4.0), changed to fit this app."

    struct Details: Decodable, Equatable {
        var mmsi: Int
        var name: String?
        var destination: String?
        var shipType: Int?
        /// Tenths of a meter.
        var draught: Double?
        var referencePointA: Double?
        var referencePointB: Double?
    }

    private struct Locations: Decodable {
        struct Feature: Decodable {
            struct Geometry: Decodable { var coordinates: [Double] }
            struct Properties: Decodable {
                var sog: Double?
                var cog: Double?
                var navStat: Int?
                var timestampExternal: Double?
            }
            var mmsi: Int
            var geometry: Geometry
            var properties: Properties
        }
        var features: [Feature]
    }

    private var details: [Int: Details] = [:]
    private var detailsAt: Date?

    func report(_ region: TrafficRegion, http: HTTP) async throws -> VesselReport {
        let headers = ["User-Agent": VesselClient.userAgent, "Digitraffic-User": "MonitorTheSituation"]
        let base = "https://meri.digitraffic.fi/api/ais/v1/"
        func since(_ hours: Double) -> Int { Int(Date.now.timeIntervalSince1970 - hours * 3600) * 1000 }
        let place = "latitude=\(region.latitude)&longitude=\(region.longitude)&radius=\(Int(region.radius * 1.852))"
        guard let positions = URL(string: base + "locations?\(place)&from=\(since(1))"),
              let list = URL(string: base + "vessels?from=\(since(12))") else { throw ServiceError.badURL }
        let data = try await http.data(positions, headers: headers)
        if detailsAt.map({ Date.now.timeIntervalSince($0) > 3600 }) ?? true, let raw = try? await http.data(list, headers: headers) {
            if let found = try? Self.decodeDetails(raw) {
                details = found
                detailsAt = .now
            }
        }
        return try Self.decode(data, details: details)
    }

    static func decodeDetails(_ data: Data) throws -> [Int: Details] {
        // The type has been called both `type` and `shipType`.
        struct Row: Decodable {
            var details: Details
            private enum Keys: String, CodingKey { case type }
            init(from decoder: Decoder) throws {
                details = try Details(from: decoder)
                if details.shipType == nil { details.shipType = try? decoder.container(keyedBy: Keys.self).decode(Int.self, forKey: .type) }
            }
        }
        let rows = try JSONDecoder().decode([Row].self, from: data)
        return Dictionary(rows.map { ($0.details.mmsi, $0.details) }, uniquingKeysWith: { (_: Details, new: Details) -> Details in new })
    }

    static func decode(_ data: Data, details: [Int: Details], now: Date = .now) throws -> VesselReport {
        guard let found = try? JSONDecoder().decode(Locations.self, from: data) else { throw ServiceError.decoding }
        let vessels = found.features.compactMap { (feature: Locations.Feature) -> Vessel? in
            let point = feature.geometry.coordinates
            guard point.count >= 2, abs(point[1]) <= 90, abs(point[0]) <= 180 else { return nil }
            let known = details[feature.mmsi]
            let row = feature.properties
            let length = (known?.referencePointA ?? 0) + (known?.referencePointB ?? 0)
            let seenAt = row.timestampExternal.map { Date(timeIntervalSince1970: $0 / 1000) } ?? now
            return Vessel(id: String(feature.mmsi), name: VesselClient.clean(known?.name), kind: VesselClient.kind(known?.shipType),
                          latitude: point[1], longitude: point[0],
                          speedKnots: row.sog.flatMap { $0 < 102.3 ? $0 : nil },
                          course: row.cog.flatMap { $0 < 360 ? $0 : nil },
                          destination: VesselClient.clean(known?.destination),
                          lengthMeters: length > 0 ? length : nil,
                          draughtMeters: known?.draught.flatMap { $0 > 0 ? $0 / 10 : nil },
                          flag: "", status: VesselClient.status(row.navStat), seenAt: min(seenAt, now))
        }
        return VesselReport(vessels: vessels, credits: [credit])
    }
}
