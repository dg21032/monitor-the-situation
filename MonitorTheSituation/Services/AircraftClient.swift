import Foundation

/// Live aircraft positions from adsb.lol (ADS-B Exchange v2 format).
struct AircraftClient: AircraftProviding {
    var http: HTTP = .shared

    func aircraft(in region: TrafficRegion) async throws -> [Aircraft] {
        guard let url = AircraftClient.url(for: region) else { throw ServiceError.badURL }
        let data = try await http.data(url, headers: ["User-Agent": VesselClient.userAgent])
        return try AircraftClient.decode(data)
    }

    static func url(for region: TrafficRegion) -> URL? {
        guard region.latitude.isFinite, region.longitude.isFinite, region.radius.isFinite else { return nil }
        let posix = Locale(identifier: "en_US_POSIX")
        let latitude = String(format: "%.4f", locale: posix, region.latitude)
        let longitude = String(format: "%.4f", locale: posix, region.longitude)
        let miles = Int(min(max(region.radius.rounded(), 1), 250))
        return URL(string: "https://api.adsb.lol/v2/lat/\(latitude)/lon/\(longitude)/dist/\(miles)")
    }

    static func decode(_ data: Data, now: Date = .now) throws -> [Aircraft] {
        guard let response = try? JSONDecoder().decode(ADSBResponse.self, from: data) else {
            throw ServiceError.decoding
        }
        return response.ac.compactMap { (element: LossyAircraft) -> Aircraft? in
            guard let row = element.value,
                  let hex = row.hex, !hex.isEmpty,
                  let latitude = row.lat, let longitude = row.lon else { return nil }
            let onGround = row.isOnGround
            // Common public threshold for GPS interference maps.
            var poorGPS = false
            if !onGround, let accuracy = row.nacP, let integrity = row.nic {
                poorGPS = accuracy < 8 && integrity < 7
            }
            let age: Double = max(0, row.seenPosition ?? row.seen ?? 0)
            let callsign = (row.flight ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Aircraft(id: hex, callsign: callsign, type: row.type ?? "",
                            latitude: latitude, longitude: longitude,
                            altitudeFeet: onGround ? nil : row.altitude, isOnGround: onGround,
                            speedKnots: row.speed, track: row.track,
                            seenAt: now.addingTimeInterval(-age), hasPoorGPS: poorGPS)
        }
    }
}

private struct ADSBResponse: Decodable {
    var ac: [LossyAircraft]

    private enum CodingKeys: String, CodingKey { case ac }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // A null list means an empty sky; a missing one means the wrong document.
        guard container.contains(.ac) else { throw ServiceError.decoding }
        if try container.decodeNil(forKey: .ac) {
            ac = []
        } else {
            ac = try container.decode([LossyAircraft].self, forKey: .ac)
        }
    }
}

private struct LossyAircraft: Decodable {
    var value: ADSBRow?
    init(from decoder: Decoder) throws {
        value = try? ADSBRow(from: decoder)
    }
}

private struct ADSBRow: Decodable {
    var hex: String?
    var flight: String?
    var type: String?
    var altitude: Double?
    var isOnGround = false
    var speed: Double?
    var track: Double?
    var lat: Double?
    var lon: Double?
    var seen: Double?
    var seenPosition: Double?
    var nic: Double?
    var nacP: Double?

    private enum CodingKeys: String, CodingKey {
        case hex, flight, t, gs, track, lat, lon, seen, nic
        case altitude = "alt_baro"
        case seenPosition = "seen_pos"
        case nacP = "nac_p"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hex = try? container.decode(String.self, forKey: .hex)
        flight = try? container.decode(String.self, forKey: .flight)
        type = try? container.decode(String.self, forKey: .t)
        altitude = try? container.decode(Double.self, forKey: .altitude)
        isOnGround = (try? container.decode(String.self, forKey: .altitude)) == "ground"
        speed = try? container.decode(Double.self, forKey: .gs)
        track = try? container.decode(Double.self, forKey: .track)
        lat = try? container.decode(Double.self, forKey: .lat)
        lon = try? container.decode(Double.self, forKey: .lon)
        seen = try? container.decode(Double.self, forKey: .seen)
        seenPosition = try? container.decode(Double.self, forKey: .seenPosition)
        nic = try? container.decode(Double.self, forKey: .nic)
        nacP = try? container.decode(Double.self, forKey: .nacP)
    }
}
