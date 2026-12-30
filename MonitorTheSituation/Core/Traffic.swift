import Foundation

/// A circle of sea and sky to watch. Radius is in nautical miles, at most 250.
struct TrafficRegion: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
    var latitude: Double
    var longitude: Double
    var radius: Double
    /// Lowercase words in a topic that point to this region.
    var keywords: [String] = []
    /// Ships pass this one north and south instead of east and west.
    var runsNorthSouth = false
    /// Set where daily transit counts are available.
    var passage: String?

    static let all: [TrafficRegion] = [
        TrafficRegion(id: "hormuz", name: "Strait of Hormuz", latitude: 26.4, longitude: 56.4, radius: 130, keywords: ["hormuz", "persian gulf", "gulf of oman"], passage: "hormuz"),
        TrafficRegion(id: "bab-el-mandeb", name: "Bab el-Mandeb", latitude: 12.8, longitude: 43.4, radius: 130, keywords: ["bab el-mandeb", "bab al-mandab", "red sea", "houthi"], runsNorthSouth: true),
        TrafficRegion(id: "suez", name: "Suez Canal", latitude: 30.4, longitude: 32.4, radius: 90, keywords: ["suez"], runsNorthSouth: true),
        TrafficRegion(id: "malacca", name: "Strait of Malacca", latitude: 2.2, longitude: 102.0, radius: 150, keywords: ["malacca", "singapore strait"]),
        TrafficRegion(id: "taiwan", name: "Taiwan Strait", latitude: 24.4, longitude: 119.6, radius: 150, keywords: ["taiwan"]),
        TrafficRegion(id: "bosporus", name: "Bosporus", latitude: 41.1, longitude: 29.0, radius: 60, keywords: ["bosporus", "bosphorus", "turkish straits"], runsNorthSouth: true),
        TrafficRegion(id: "black-sea", name: "Western Black Sea", latitude: 45.0, longitude: 31.0, radius: 200, keywords: ["black sea", "odesa", "odessa"]),
        TrafficRegion(id: "panama", name: "Panama Canal", latitude: 9.1, longitude: -79.7, radius: 60, keywords: ["panama"], runsNorthSouth: true),
        TrafficRegion(id: "dover", name: "Strait of Dover", latitude: 51.0, longitude: 1.4, radius: 60, keywords: ["dover", "english channel"]),
        TrafficRegion(id: "gibraltar", name: "Strait of Gibraltar", latitude: 35.95, longitude: -5.6, radius: 70, keywords: ["gibraltar"]),
        TrafficRegion(id: "baltic", name: "Gulf of Finland", latitude: 59.8, longitude: 25.2, radius: 120, keywords: ["baltic", "gulf of finland", "shadow fleet"]),
        TrafficRegion(id: "florida", name: "Florida Straits", latitude: 24.0, longitude: -81.5, radius: 150, keywords: ["florida strait", "cuba", "havana"]),
    ]

    static func preset(_ id: String) -> TrafficRegion? { all.first { $0.id == id } }

    /// The region a topic is about, if it names one.
    static func matching(_ topic: String) -> TrafficRegion? {
        let text = topic.lowercased()
        return all.first { region in region.keywords.contains { text.contains($0) } }
    }

    /// True within the circle.
    func contains(latitude: Double, longitude: Double) -> Bool {
        distance(latitude: latitude, longitude: longitude) <= radius
    }

    /// Nautical miles from the center.
    func distance(latitude other: Double, longitude otherLongitude: Double) -> Double {
        let toRadians = Double.pi / 180
        let a = latitude * toRadians
        let b = other * toRadians
        let halfLat = (b - a) / 2
        let halfLon = (otherLongitude - longitude) * toRadians / 2
        let h = sin(halfLat) * sin(halfLat) + cos(a) * cos(b) * sin(halfLon) * sin(halfLon)
        return 2 * 3440.065 * asin(min(1, h.squareRoot()))
    }
}

struct Aircraft: Identifiable, Codable, Hashable, Sendable {
    /// Transponder address.
    var id: String
    var callsign: String
    /// ICAO type code such as B77W, when known.
    var type: String
    var latitude: Double
    var longitude: Double
    /// Nil when on the ground or not sent.
    var altitudeFeet: Double?
    var isOnGround: Bool
    var speedKnots: Double?
    var track: Double?
    var seenAt: Date
    /// The aircraft itself reports that its GPS position is unreliable. Many at once suggests interference.
    var hasPoorGPS: Bool
}

enum VesselKind: String, Codable, CaseIterable, Sendable {
    case tanker, cargo, passenger, pleasure, fishing, service, other, unknown
    var label: String {
        switch self {
        case .tanker: "Tanker"
        case .cargo: "Cargo"
        case .passenger: "Passenger"
        case .pleasure: "Yacht or sailing"
        case .fishing: "Fishing"
        case .service: "Tug or service"
        case .other: "Other"
        case .unknown: "Type not sent"
        }
    }
}

struct Vessel: Identifiable, Codable, Hashable, Sendable {
    /// MMSI, the radio identity.
    var id: String
    var name: String
    var kind: VesselKind
    var latitude: Double
    var longitude: Double
    var speedKnots: Double?
    var course: Double?
    /// As typed by the crew. Often abbreviated or out of date.
    var destination: String
    var lengthMeters: Double?
    var draughtMeters: Double?
    var flag: String
    /// "Under way", "At anchor", "Moored" and so on.
    var status: String
    var seenAt: Date

    var isMoving: Bool { (speedKnots ?? 0) >= 1 }
}

struct VesselReport: Sendable {
    var vessels: [Vessel]
    /// Credits the source asks to be shown with its data.
    var credits: [String]
    /// Seconds until the source has something new.
    var interval: TimeInterval = 120
}

/// Ships through a passage on one UTC day: IMF PortWatch counts, or in the App Store edition the open tracker's.
struct DailyTransits: Codable, Hashable, Identifiable, Sendable {
    var date: Date
    var total: Int
    var tankers: Int
    var id: Date { date }
}

/// One count of a region, kept so that today can be compared with usual.
struct TrafficReading: Codable, Hashable, Identifiable, Sendable {
    var date: Date
    var aircraft: Int?
    var poorGPS: Int?
    var vessels: Int?
    var tankers: Int?
    var movingVessels: Int?
    var id: Date { date }
}
