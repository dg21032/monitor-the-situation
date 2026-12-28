import XCTest
@testable import MonitorTheSituation

final class CatchUpBuilderTests: XCTestCase {
    private let left = Date(timeIntervalSince1970: 1_800_000_000)
    private let boardID = UUID()

    private func mark(prices: [String: Double] = [:]) -> VisitMark {
        VisitMark(boardID: boardID, leftAt: left, prices: prices)
    }

    private func development(_ id: String, outlets: Int, status: DevelopmentStatus) -> Development {
        Development(id: id, title: "Story \(id)", status: status, score: 50,
                    sourceNames: (0..<outlets).map { "Outlet \($0)" }, itemIDs: [],
                    previousItemCount: 0, latestAt: left, keywords: [])
    }

    private func report(_ developments: [Development], after seconds: TimeInterval = 60) -> SitRep {
        let date = left.addingTimeInterval(seconds)
        return SitRep(boardID: boardID, createdAt: date, windowStart: left, headline: "", assessment: "",
                      developments: developments, marketNotes: [], watchNext: [], newItemCount: 1,
                      sourceCount: 1, origin: .rules)
    }

    /// A thread with one point, `seconds` away from the mark.
    private func thread(_ id: String, outlets: Int, status: DevelopmentStatus,
                        at seconds: TimeInterval = -60) -> StoryThread {
        let date = left.addingTimeInterval(seconds)
        return StoryThread(id: id, aliases: [id], firstSeenAt: date, lastSeenAt: date,
                           points: [StoryPoint(date: date, outletCount: outlets, status: status)],
                           outlets: [], titles: [], itemIDs: [])
    }

    private func make(_ latest: SitRep?, _ threads: [StoryThread] = [], prices: [String: Double] = [:],
                      old: [String: Double] = [:], refreshedAt: Date? = nil) -> CatchUp {
        CatchUpBuilder.make(mark: mark(prices: old), latest: latest, threads: threads,
                            prices: prices, refreshedAt: refreshedAt)
    }

    func testEachChangeKind() {
        let latest = report([
            development("new", outlets: 2, status: .new),
            development("rose", outlets: 2, status: .steady),
            development("grew", outlets: 11, status: .escalating),
            development("quiet", outlets: 3, status: .fading)
        ])
        let threads = [
            thread("new", outlets: 2, status: .new, at: 60),
            thread("rose", outlets: 2, status: .steady, at: 60),
            thread("grew", outlets: 4, status: .steady),
            thread("quiet", outlets: 3, status: .steady)
        ]
        let result = make(latest, threads)
        XCTAssertEqual(result.stories.map(\.id), ["new", "rose", "grew", "quiet"])
        XCTAssertEqual(result.stories.map(\.change), [.new, .rose, .grew(from: 4, to: 11), .quieter])
    }

    func testUnchangedIsLeftOut() {
        let latest = report([development("a", outlets: 3, status: .steady),
                             development("b", outlets: 3, status: .fading)])
        let threads = [thread("a", outlets: 3, status: .steady), thread("b", outlets: 3, status: .fading)]
        XCTAssertTrue(make(latest, threads).stories.isEmpty)
    }

    func testAtMostFiveStoriesInReportOrder() {
        let latest = report((0..<7).map { development("s\($0)", outlets: 1, status: .new) })
        XCTAssertEqual(make(latest).stories.map(\.id), ["s0", "s1", "s2", "s3", "s4"])
    }

    func testOldReportGivesNoStories() {
        let latest = report([development("a", outlets: 1, status: .new)], after: -60)
        XCTAssertTrue(make(latest).stories.isEmpty)
    }

    func testPriceLimitOrderAndZero() {
        let old: [String: Double] = ["A": 100, "B": 100, "C": 100, "D": 100, "E": 100, "Z": 0]
        let new: [String: Double] = ["A": 101, "B": 95, "C": 103, "D": 100.5, "E": 102, "Z": 10]
        let result = make(nil, prices: new, old: old)
        XCTAssertEqual(result.moves.map(\.symbol), ["B", "C", "E"])
        XCTAssertEqual(result.moves.first?.percent ?? 0, -5, accuracy: 0.0001)
    }

    func testOnePercentCounts() {
        XCTAssertEqual(make(nil, prices: ["A": 101], old: ["A": 100]).moves.count, 1)
    }

    func testFailedRefreshIsUnchecked() {
        XCTAssertFalse(make(nil).isChecked)
        XCTAssertFalse(make(nil, refreshedAt: left.addingTimeInterval(-60)).isChecked)
        XCTAssertTrue(make(nil, refreshedAt: left.addingTimeInterval(60)).isChecked)
    }
}
