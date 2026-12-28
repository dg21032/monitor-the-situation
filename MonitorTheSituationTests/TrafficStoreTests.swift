import XCTest
@testable import MonitorTheSituation

final class TrafficAnalyzerTests: XCTestCase {
    private let hormuz = TrafficRegion.all[0]
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }
    private let now = Date(timeIntervalSince1970: 1_798_459_200)

    private func plane(_ id: Int, poorGPS: Bool = false, onGround: Bool = false) -> Aircraft {
        Aircraft(id: "\(id)", callsign: "", type: "", latitude: 26, longitude: 56, altitudeFeet: 30_000,
                 isOnGround: onGround, speedKnots: 400, track: 90, seenAt: now, hasPoorGPS: poorGPS)
    }

    private func history(_ count: Int, days: Int) -> [TrafficReading] {
        (1...days).map { (day: Int) -> TrafficReading in
            TrafficReading(date: now.addingTimeInterval(-86_400 * Double(day)), aircraft: count)
        }
    }

    func testFewReadingsMakeNoComparison() {
        let found = TrafficAnalyzer.findings(region: hormuz, aircraft: (0..<10).map { plane($0) }, vessels: [],
                                             history: history(60, days: 4), now: now, calendar: utc)
        XCTAssertEqual(found.map(\.text), ["10 planes in range."])
    }

    func testDropAgainstUsualIsUnusual() {
        let found = TrafficAnalyzer.findings(region: hormuz, aircraft: (0..<10).map { plane($0) }, vessels: [],
                                             history: history(60, days: 6), now: now, calendar: utc)
        XCTAssertEqual(found.first?.isUnusual, true)
        XCTAssertEqual(found.first?.text.contains("about 60"), true)
    }

    func testOtherTimesOfDayAreIgnored() {
        let shifted = history(60, days: 6).map { (reading: TrafficReading) -> TrafficReading in
            TrafficReading(date: reading.date.addingTimeInterval(-10 * 3600), aircraft: reading.aircraft)
        }
        XCTAssertNil(TrafficAnalyzer.usual(\.aircraft, in: shifted, now: now, calendar: utc))
    }

    func testPoorGPSNeedsSeveralPlanes() {
        let two = [plane(1, poorGPS: true), plane(2, poorGPS: true), plane(3)]
        XCTAssertFalse(TrafficAnalyzer.findings(region: hormuz, aircraft: two, vessels: [], history: []).contains { $0.id == "gps" })
        let three = two + [plane(4, poorGPS: true)]
        XCTAssertTrue(TrafficAnalyzer.findings(region: hormuz, aircraft: three, vessels: [], history: []).contains { $0.id == "gps" })
    }

    func testTransitsAgainstAYearEarlier() {
        let days = (0..<500).map { (index: Int) -> DailyTransits in
            DailyTransits(date: Date(timeIntervalSince1970: Double(1_740_700_800 + index * 86_400)), total: index < 400 ? 100 : 3, tankers: 1)
        }
        let found = TrafficAnalyzer.transitFinding(days)
        XCTAssertEqual(found?.isUnusual, true)
        XCTAssertEqual(found?.text.hasPrefix("3.0 ships a day"), true)
        XCTAssertEqual(found?.text.hasSuffix("it was 100."), true)
        XCTAssertNil(TrafficAnalyzer.transitFinding([]))
    }

    func testTankerFlowDirection() {
        let ships = [TrafficFixtures.vessel("1", course: 100), TrafficFixtures.vessel("2", course: 280),
                     TrafficFixtures.vessel("3", course: 270), TrafficFixtures.vessel("4", course: 90, speed: 0)]
        let flow = TrafficAnalyzer.flow(of: ships, region: hormuz)
        XCTAssertEqual(flow.forward, 1)
        XCTAssertEqual(flow.back, 2)
    }
}

enum TrafficFixtures {
    static func vessel(_ id: String, kind: VesselKind = .tanker, course: Double? = nil, speed: Double = 12, length: Double? = nil) -> Vessel {
        Vessel(id: id, name: "", kind: kind, latitude: 26.5, longitude: 56.4, speedKnots: speed, course: course, destination: "",
               lengthMeters: length, draughtMeters: nil, flag: "", status: "", seenAt: .now)
    }
}

private struct FakePlanes: AircraftProviding {
    var error: ServiceError?
    func aircraft(in region: TrafficRegion) async throws -> [Aircraft] {
        try? await Task.sleep(for: .milliseconds(40))
        if let error { throw error }
        return [Aircraft(id: "a", callsign: "TEST1", type: "", latitude: 26, longitude: 56, altitudeFeet: nil,
                         isOnGround: false, speedKnots: nil, track: nil, seenAt: .now, hasPoorGPS: false)]
    }
}

private struct FakeShips: VesselProviding {
    func vessels(in region: TrafficRegion) async throws -> VesselReport {
        // Overlaps the plane request, as it does live.
        try? await Task.sleep(for: .milliseconds(20))
        return VesselReport(vessels: [TrafficFixtures.vessel("1")], credits: ["Credit"])
    }
}

private struct FakeTransits: TransitProviding {
    func transits(passage: String) async throws -> [DailyTransits] { throw ServiceError.offline }
}

@MainActor
final class TrafficStoreTests: XCTestCase {
    private func store(_ planes: FakePlanes) -> TrafficStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        return TrafficStore(aircraft: planes, vessels: FakeShips(), transits: FakeTransits(), disk: DiskStore(folder: folder))
    }

    private func wait(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    func testWatchingLoadsAndRecords() async {
        let store = store(FakePlanes())
        let region = TrafficRegion.all[0]
        let watching = Task { await store.watch(region) }
        await wait { !store.snapshot(region).history.isEmpty }
        XCTAssertEqual(store.snapshot(region).aircraft?.count, 1)
        XCTAssertEqual(store.snapshot(region).history.first?.aircraft, 1)
        XCTAssertEqual(store.snapshot(region).history.first?.tankers, 1)
        XCTAssertEqual(store.snapshot(region).credits, ["Credit"])
        watching.cancel()
        await watching.value
    }

    func testDailyLimitIsExplained() async {
        let store = store(FakePlanes(error: .badStatus(429)))
        let region = TrafficRegion.all[0]
        let watching = Task { await store.watch(region) }
        await wait { store.snapshot(region).aircraftError != nil }
        XCTAssertEqual(store.snapshot(region).aircraftError?.contains("daily limit"), true)
        watching.cancel()
        await watching.value
    }

    func testTankersComeFirstThenLongest() {
        let ships = [TrafficFixtures.vessel("cargo", kind: .cargo, length: 400), TrafficFixtures.vessel("small", length: 100),
                     TrafficFixtures.vessel("large", length: 330)]
        XCTAssertEqual(TrafficStore.ordered(ships).map(\.id), ["large", "small", "cargo"])
    }

    func testStraitBoardsGetTheModule() {
        let board = BoardTemplates.traffic(TrafficRegion.all[0])
        XCTAssertEqual(board.kind, .traffic)
        XCTAssertEqual(board.trafficRegion.id, "hormuz")
    }
}
