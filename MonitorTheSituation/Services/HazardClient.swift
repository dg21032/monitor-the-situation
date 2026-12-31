import Foundation

/// Recent earthquakes from USGS and open natural events from NASA EONET.
struct HazardClient: HazardProviding {
    var http: HTTP = .shared

    func hazards() async throws -> [SignalItem] {
        async let quakeResult = fetch("https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/4.5_week.geojson") { data in
            try HazardClient.decodeUSGS(data)
        }
        async let eventResult = fetch("https://eonet.gsfc.nasa.gov/api/v3/events?status=open&days=14&limit=100") { data in
            try HazardClient.decodeEONET(data)
        }
        let results = await [quakeResult, eventResult]
        try Task.checkCancellation()

        var items: [SignalItem] = []
        var failure: Error?
        var succeeded = false
        for result in results {
            switch result {
            case .success(let loaded):
                items += loaded
                succeeded = true
            case .failure(let error):
                failure = error
            }
        }
        if !succeeded, let failure { throw failure }
        return items.sorted { $0.publishedAt > $1.publishedAt }
    }

    private func fetch(_ address: String,
                       decode: @Sendable (Data) throws -> [SignalItem]) async -> Result<[SignalItem], Error> {
        guard let url = URL(string: address) else { return .failure(ServiceError.badURL) }
        do {
            let data = try await http.data(url, timeout: 10)
            return .success(try decode(data))
        } catch {
            return .failure(error)
        }
    }

    static func decodeUSGS(_ data: Data, now: Date = .now) throws -> [SignalItem] {
        guard let response = try? JSONDecoder().decode(USGSResponse.self, from: data) else {
            throw ServiceError.decoding
        }
        return response.features.compactMap { (element: Lossy<USGSFeature>) -> SignalItem? in
            guard let feature = element.value,
                  let coordinates = feature.geometry?.coordinates, coordinates.count >= 2,
                  let time = feature.properties.time else { return nil }
            let properties = feature.properties
            let title = properties.title ?? properties.place ?? "Earthquake"
            let depth = coordinates.count > 2 ? "Depth \(Int(coordinates[2].rounded())) km" : ""
            let date = Date(timeIntervalSince1970: time / 1000)
            return SignalItem(id: "usgs-" + feature.id, kind: .hazard, title: title, summary: depth,
                              url: properties.url.flatMap { URL(string: $0) },
                              sourceID: "usgs", sourceName: "USGS", publishedAt: min(date, now),
                              latitude: coordinates[1], longitude: coordinates[0], magnitude: properties.mag)
        }
    }

    static func decodeEONET(_ data: Data, now: Date = .now) throws -> [SignalItem] {
        guard let response = try? JSONDecoder().decode(EONETResponse.self, from: data) else {
            throw ServiceError.decoding
        }
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        return response.events.compactMap { (element: Lossy<EONETEvent>) -> SignalItem? in
            guard let event = element.value else { return nil }
            // The last point is the latest position. Polygons have no coordinates here.
            guard let geometry = event.geometry.last(where: { $0.point != nil }),
                  let point = geometry.point else { return nil }
            let date = geometry.date.flatMap { plain.date(from: $0) ?? fractional.date(from: $0) } ?? now
            let address = event.sources?.first?.url ?? event.link
            return SignalItem(id: "eonet-" + event.id, kind: .hazard, title: event.title,
                              summary: event.categories?.first?.title ?? "",
                              url: address.flatMap { URL(string: $0) },
                              sourceID: "eonet", sourceName: "NASA EONET", publishedAt: min(date, now),
                              latitude: point.latitude, longitude: point.longitude)
        }
    }
}

/// Lets one malformed element be skipped instead of failing the whole array.
private struct Lossy<Value: Decodable>: Decodable {
    var value: Value?
    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

private struct USGSResponse: Decodable {
    var features: [Lossy<USGSFeature>]
}

private struct USGSFeature: Decodable {
    struct Properties: Decodable {
        var mag: Double?
        var place: String?
        var time: Double?
        var url: String?
        var title: String?
    }
    struct Geometry: Decodable { var coordinates: [Double] }
    var id: String
    var properties: Properties
    var geometry: Geometry?
}

private struct EONETResponse: Decodable {
    var events: [Lossy<EONETEvent>]
}

private struct EONETEvent: Decodable {
    struct Category: Decodable { var title: String? }
    struct Source: Decodable { var url: String? }
    var id: String
    var title: String
    var link: String?
    var categories: [Category]?
    var sources: [Source]?
    var geometry: [EONETGeometry]
}

private struct EONETGeometry: Decodable {
    struct Point {
        var latitude: Double
        var longitude: Double
    }
    var date: String?
    var point: Point?

    private enum CodingKeys: String, CodingKey { case date, type, coordinates }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try? container.decode(String.self, forKey: .date)
        let type = try? container.decode(String.self, forKey: .type)
        if type == "Point", let pair = try? container.decode([Double].self, forKey: .coordinates), pair.count >= 2 {
            point = Point(latitude: pair[1], longitude: pair[0])
        }
    }
}
