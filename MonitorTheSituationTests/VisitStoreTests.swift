import XCTest
@testable import MonitorTheSituation

@MainActor
final class VisitStoreTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let boardID = UUID()

    private func makeDisk() -> DiskStore {
        DiskStore(folder: FileManager.default.temporaryDirectory.appending(path: "visits-\(UUID().uuidString)"))
    }

    private func later(minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    func testNoMarkShowsNothing() {
        let visits = VisitStore(store: makeDisk())
        visits.arrive(boardID, now: start)
        XCTAssertNil(visits.anchors[boardID])
    }

    func testTwentyNineAndThirtyMinutes() {
        let visits = VisitStore(store: makeDisk())
        visits.leave(boardID, prices: ["A": 1], now: start)
        visits.arrive(boardID, now: later(minutes: 29))
        XCTAssertNil(visits.anchors[boardID])

        visits.leave(boardID, prices: ["A": 2], now: start)
        visits.arrive(boardID, now: later(minutes: 30))
        XCTAssertEqual(visits.anchors[boardID]?.prices, ["A": 2])
    }

    func testRepeatedArriveDoesNothing() {
        let visits = VisitStore(store: makeDisk())
        visits.leave(boardID, prices: [:], now: start)
        visits.arrive(boardID, now: later(minutes: 10))
        visits.arrive(boardID, now: later(minutes: 60))
        XCTAssertNil(visits.anchors[boardID])
    }

    func testDismissStaysDismissedForTheVisit() {
        let visits = VisitStore(store: makeDisk())
        visits.leave(boardID, prices: [:], now: start)
        visits.arrive(boardID, now: later(minutes: 45))
        XCTAssertNotNil(visits.anchors[boardID])
        visits.dismiss(boardID)
        visits.arrive(boardID, now: later(minutes: 46))
        XCTAssertNil(visits.anchors[boardID])
    }

    func testCardSurvivesAShortAbsence() {
        let visits = VisitStore(store: makeDisk())
        visits.leave(boardID, prices: [:], now: start)
        visits.arrive(boardID, now: later(minutes: 60))
        visits.leave(boardID, prices: [:], now: later(minutes: 61))
        visits.arrive(boardID, now: later(minutes: 62))
        XCTAssertEqual(visits.anchors[boardID]?.leftAt, start)
    }

    func testMarksSurviveReload() {
        let disk = makeDisk()
        VisitStore(store: disk).leave(boardID, prices: ["A": 3], now: start)
        let reloaded = VisitStore(store: disk)
        reloaded.arrive(boardID, now: later(minutes: 31))
        XCTAssertEqual(reloaded.anchors[boardID], VisitMark(boardID: boardID, leftAt: start, prices: ["A": 3]))
    }
}
