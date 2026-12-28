import XCTest
@testable import MonitorTheSituation

final class ServiceVolumeTests: XCTestCase {
    func testQueryConversion() {
        XCTAssertEqual(VolumeClient.gdeltQuery("a b OR c"), "(\"a b\" OR c)")
        XCTAssertEqual(VolumeClient.gdeltQuery("Strait of Hormuz"), "\"Strait of Hormuz\"")
        XCTAssertEqual(VolumeClient.gdeltQuery("wildfire"), "wildfire")
    }

    func testDecode() throws {
        let json = #"{"timeline":[{"series":"Volume Intensity","data":[{"date":"20261228T093000Z","value":0.25}]}]}"#
        let points = try VolumeClient.decode(Data(json.utf8))
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points.first?.value, 0.25)
        XCTAssertEqual(points.first?.date, ISO8601DateFormatter().date(from: "2026-12-28T09:30:00Z"))
    }

    func testRateLimitText() {
        let data = Data("Please limit requests to one every 5 seconds.".utf8)
        XCTAssertThrowsError(try VolumeClient.decode(data)) { error in
            XCTAssertEqual(error as? ServiceError, .badStatus(429))
        }
    }

    func testEmptyIsNoData() {
        XCTAssertThrowsError(try VolumeClient.decode(Data("{}".utf8))) { error in
            XCTAssertEqual(error as? ServiceError, .noData)
        }
    }
}
