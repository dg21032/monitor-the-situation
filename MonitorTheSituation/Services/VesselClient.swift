import Foundation

/// Ship positions from the Open Waters AIS snapshot. No key; 20 area requests a minute are allowed.
struct VesselClient: VesselProviding {
    var http: HTTP = .shared

    static let userAgent = "MonitorTheSituation/1.0 (+https://github.com/dg21032/monitor-the-situation)"

    func vessels(in region: TrafficRegion) async throws -> VesselReport {
        guard let url = VesselClient.url(for: region) else { throw ServiceError.badURL }
        return try VesselClient.decode(try await http.data(url, headers: ["User-Agent": VesselClient.userAgent]))
    }

    static func url(for region: TrafficRegion) -> URL? {
        let posix = Locale(identifier: "en_US_POSIX")
        let box = boundingBox(for: region).map { String(format: "%.3f", locale: posix, $0) }.joined(separator: ",")
        return URL(string: "https://ais.openwaters.io/v1/vessels?bbox=\(box)&max_age=2h")
    }

    /// South, west, north, east around the region's circle.
    static func boundingBox(for region: TrafficRegion) -> [Double] {
        let latitudeSpan: Double = region.radius / 60
        let shrink: Double = max(cos(region.latitude * Double.pi / 180), 0.01)
        let longitudeSpan: Double = latitudeSpan / shrink
        return [max(region.latitude - latitudeSpan, -90), max(region.longitude - longitudeSpan, -180),
                min(region.latitude + latitudeSpan, 90), min(region.longitude + longitudeSpan, 180)]
    }

    static func decode(_ data: Data, now: Date = .now) throws -> VesselReport {
        guard let response = try? JSONDecoder().decode(ShipResponse.self, from: data) else { throw ServiceError.decoding }
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let vessels = response.features.compactMap { (element: LossyShip) -> Vessel? in
            guard let ship = element.value, ship.kind == nil || ship.kind == "vessel" else { return nil }
            let stamp = ship.positionAt ?? ""
            let seenAt = plain.date(from: stamp) ?? fractional.date(from: stamp) ?? now
            return Vessel(id: String(ship.mmsi), name: clean(ship.name), kind: kind(ship.type),
                          latitude: ship.latitude, longitude: ship.longitude,
                          speedKnots: ship.speed.flatMap { $0 < 102.3 ? $0 : nil },
                          course: ship.course.flatMap { $0 < 360 ? $0 : nil },
                          destination: clean(ship.destination),
                          lengthMeters: ship.length.flatMap { $0 > 0 ? $0 : nil },
                          draughtMeters: ship.draught.flatMap { $0 > 0 ? $0 : nil },
                          flag: flag(ship.flag), status: status(ship.status), seenAt: min(seenAt, now))
        }
        return VesselReport(vessels: vessels, credits: (response.attribution ?? [:]).values.sorted())
    }

    static func kind(_ code: Int?) -> VesselKind {
        guard let code, code != 0 else { return .unknown }
        switch code {
        case 80...89: return .tanker
        case 70...79: return .cargo
        case 60...69: return .passenger
        case 36, 37: return .pleasure
        case 30: return .fishing
        case 31...35, 50...59: return .service
        default: return .other
        }
    }

    static func status(_ code: Int?) -> String {
        switch code {
        case 0: return "Under way"
        case 1: return "At anchor"
        case 2: return "Not under command"
        case 3: return "Restricted"
        case 4: return "Limited by draught"
        case 5: return "Moored"
        case 6: return "Aground"
        case 7: return "Fishing"
        case 8: return "Sailing"
        default: return ""
        }
    }

    private static func flag(_ code: String?) -> String {
        guard let code, code.count == 2 else { return "" }
        return Locale.current.localizedString(forRegionCode: code) ?? code
    }

    private static func clean(_ text: String?) -> String {
        (text ?? "").replacingOccurrences(of: "@", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct ShipResponse: Decodable {
    var features: [LossyShip]
    var attribution: [String: String]?
}

private struct LossyShip: Decodable {
    var value: ShipRow?
    init(from decoder: Decoder) throws { value = try? ShipRow(from: decoder) }
}

private struct ShipRow: Decodable {
    var mmsi: Int
    var latitude: Double
    var longitude: Double
    var kind: String?
    var name: String?
    var type: Int?
    var speed: Double?
    var course: Double?
    var status: Int?
    var destination: String?
    var draught: Double?
    var length: Double?
    var flag: String?
    var positionAt: String?

    private enum FeatureKeys: String, CodingKey { case geometry, properties }
    private enum GeometryKeys: String, CodingKey { case coordinates }
    private enum Keys: String, CodingKey {
        case mmsi, kind, name, type, destination, draught, length, flag
        case speed = "sog"
        case course = "cog"
        case status = "nav_status"
        case positionAt = "position_at"
    }

    init(from decoder: Decoder) throws {
        let feature = try decoder.container(keyedBy: FeatureKeys.self)
        let point = try feature.nestedContainer(keyedBy: GeometryKeys.self, forKey: .geometry).decode([Double].self, forKey: .coordinates)
        guard point.count >= 2, abs(point[1]) <= 90, abs(point[0]) <= 180 else { throw ServiceError.decoding }
        longitude = point[0]
        latitude = point[1]
        let row = try feature.nestedContainer(keyedBy: Keys.self, forKey: .properties)
        mmsi = try row.decode(Int.self, forKey: .mmsi)
        kind = try? row.decode(String.self, forKey: .kind)
        name = try? row.decode(String.self, forKey: .name)
        type = try? row.decode(Int.self, forKey: .type)
        speed = try? row.decode(Double.self, forKey: .speed)
        course = try? row.decode(Double.self, forKey: .course)
        status = try? row.decode(Int.self, forKey: .status)
        destination = try? row.decode(String.self, forKey: .destination)
        draught = try? row.decode(Double.self, forKey: .draught)
        length = try? row.decode(Double.self, forKey: .length)
        flag = try? row.decode(String.self, forKey: .flag)
        positionAt = try? row.decode(String.self, forKey: .positionAt)
    }
}
