import XCTest
@testable import MonitorTheSituation

final class TrafficClientTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testAircraftDecoding() throws {
        let json = """
        {"ac":[
          {"hex":"896001","flight":"UAE12   ","t":"B77W","alt_baro":35000,"gs":480.1,"track":120.2,
           "lat":26.1,"lon":56.2,"seen_pos":1.5,"nic":0,"nac_p":0},
          {"hex":"~2a0001","alt_baro":"ground","lat":26.2,"lon":56.3,"nic":0,"nac_p":0,"gs":"fast"},
          {"hex":"896002","alt_baro":1000},
          "junk"
        ],"now":1234567890123,"total":4}
        """
        let aircraft = try AircraftClient.decode(Data(json.utf8), now: now)
        XCTAssertEqual(aircraft.map { $0.id }, ["896001", "~2a0001"])
        let first = try XCTUnwrap(aircraft.first)
        XCTAssertEqual(first.callsign, "UAE12")
        XCTAssertEqual(first.altitudeFeet, 35000)
        XCTAssertEqual(first.seenAt, now.addingTimeInterval(-1.5))
        XCTAssertTrue(first.hasPoorGPS)
        let second = try XCTUnwrap(aircraft.last)
        XCTAssertTrue(second.isOnGround)
        XCTAssertNil(second.altitudeFeet)
        XCTAssertNil(second.speedKnots)
        XCTAssertFalse(second.hasPoorGPS)
    }

    func testAircraftEmptyAndMissingList() throws {
        XCTAssertEqual(try AircraftClient.decode(Data(#"{"ac":null}"#.utf8)).count, 0)
        XCTAssertThrowsError(try AircraftClient.decode(Data(#"{"total":0}"#.utf8))) { error in
            XCTAssertEqual(error as? ServiceError, ServiceError.decoding)
        }
    }

    func testVesselDecoding() throws {
        let json = """
        {"type":"FeatureCollection","attribution":{"aishub":"Open Waters AIS. AISHub"},"features":[
        {"type":"Feature","geometry":{"type":"Point","coordinates":[54.3,24.4]},"properties":{"mmsi":375894000,"kind":"vessel",
        "name":"TEST@@ ","type":81,"sog":4.5,"cog":108.5,"nav_status":0,"destination":"FUJAIRAH","draught":3.9,"length":58,"flag":"PA",
        "position_at":"2026-12-28T20:46:23Z"}},
        {"type":"Feature","geometry":{"type":"Point","coordinates":[54.3,24.4]},"properties":{"mmsi":1,"kind":"gear"}},
        {"type":"Feature","geometry":null,"properties":{"mmsi":2}},
        {"type":"Feature","geometry":{"type":"Point","coordinates":[54.3,24.4]},"properties":{"mmsi":3,"sog":102.3,"cog":360,"draught":0}}]}
        """
        let report = try VesselClient.decode(Data(json.utf8))
        XCTAssertEqual(report.vessels.map(\.id), ["375894000", "3"])
        XCTAssertEqual(report.credits, ["Open Waters AIS. AISHub"])
        let first = try XCTUnwrap(report.vessels.first)
        XCTAssertEqual(first.name, "TEST")
        XCTAssertEqual(first.kind, .tanker)
        XCTAssertEqual(first.status, "Under way")
        XCTAssertEqual(first.latitude, 24.4)
        XCTAssertTrue(first.isMoving)
        let bare = try XCTUnwrap(report.vessels.last)
        XCTAssertNil(bare.speedKnots)
        XCTAssertNil(bare.course)
        XCTAssertNil(bare.draughtMeters)
        XCTAssertThrowsError(try VesselClient.decode(Data("[]".utf8)))
    }

    func testTransitDecoding() throws {
        let days = try TransitClient.decode(Data("date,n_total,n_tanker,n_cargo\n2026-12-20,3,0,3\nbad\n2026-12-19,6,2,4\n".utf8))
        XCTAssertEqual(days.map(\.total), [6, 3])
        XCTAssertThrowsError(try TransitClient.decode(Data("<html>".utf8)))
    }

    func testBoundingBoxesStayUnderTheAreaLimit() {
        for region in TrafficRegion.all {
            let box = VesselClient.boundingBox(for: region)
            XCTAssertLessThan((box[2] - box[0]) * (box[3] - box[1]), 100, region.name)
        }
    }

    func testRegions() throws {
        XCTAssertEqual(TrafficRegion.matching("Tension in the Strait of HORMUZ")?.id, "hormuz")
        XCTAssertNil(TrafficRegion.matching("Interest rates"))
        let region = try XCTUnwrap(TrafficRegion.preset("hormuz"))
        XCTAssertEqual(region.distance(latitude: region.latitude, longitude: region.longitude), 0, accuracy: 0.001)
        XCTAssertEqual(region.distance(latitude: region.latitude + 1, longitude: region.longitude), 60, accuracy: 0.1)
        XCTAssertTrue(region.contains(latitude: region.latitude + 2, longitude: region.longitude))
        XCTAssertFalse(region.contains(latitude: region.latitude + 3, longitude: region.longitude))
    }
}
