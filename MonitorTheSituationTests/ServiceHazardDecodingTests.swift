import XCTest
@testable import MonitorTheSituation

final class ServiceHazardDecodingTests: XCTestCase {
    func testUSGS() throws {
        let json = """
        {"type":"FeatureCollection","features":[
          {"id":"us1","properties":{"mag":6.1,"place":"Somewhere","time":1790000000000,
           "url":"https://earthquake.usgs.gov/e/us1","title":"M 6.1 - Somewhere"},
           "geometry":{"type":"Point","coordinates":[142.5,38.1,10.2]}},
          {"id":"broken"}
        ]}
        """
        let items = try HazardClient.decodeUSGS(Data(json.utf8), now: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(items.count, 1)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.id, "usgs-us1")
        XCTAssertEqual(item.magnitude, 6.1)
        XCTAssertEqual(item.latitude, 38.1)
        XCTAssertEqual(item.longitude, 142.5)
        XCTAssertEqual(item.publishedAt, Date(timeIntervalSince1970: 1_790_000_000))
    }

    func testEONETSkipsPolygons() throws {
        let json = """
        {"events":[
          {"id":"EONET_1","title":"Storm","categories":[{"id":"severeStorms","title":"Severe Storms"}],
           "sources":[{"id":"X","url":"https://example.com/storm"}],
           "geometry":[
             {"date":"2026-09-01T00:00:00Z","type":"Point","coordinates":[-60.0,15.0]},
             {"date":"2026-09-02T00:00:00Z","type":"Point","coordinates":[-62.0,16.0]},
             {"date":"2026-09-03T00:00:00Z","type":"Polygon","coordinates":[[[0,0],[1,0],[1,1],[0,0]]]}
           ]},
          {"id":"EONET_2","title":"Area only",
           "geometry":[{"date":"2026-09-01T00:00:00Z","type":"Polygon","coordinates":[[[0,0],[1,0],[1,1],[0,0]]]}]}
        ]}
        """
        let items = try HazardClient.decodeEONET(Data(json.utf8), now: Date(timeIntervalSince1970: 1_900_000_000))
        XCTAssertEqual(items.count, 1)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.id, "eonet-EONET_1")
        XCTAssertEqual(item.sourceName, "NASA EONET")
        XCTAssertEqual(item.latitude, 16.0)
        XCTAssertEqual(item.longitude, -62.0)
        XCTAssertNil(item.magnitude)
    }

    func testGarbageThrows() {
        XCTAssertThrowsError(try HazardClient.decodeUSGS(Data("oops".utf8)))
        XCTAssertThrowsError(try HazardClient.decodeEONET(Data("oops".utf8)))
    }
}
