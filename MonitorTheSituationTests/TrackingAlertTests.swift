import XCTest
@testable import MonitorTheSituation

private final class QuietCenter: AlertNotifying, @unchecked Sendable {
    func permission() async -> AlertPermission { .allowed }
    func requestPermission() async -> Bool { true }
    func post(_ notice: AlertNotice) async {}
}

final class TrackingAlertTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_459_200)
    private let board = Board(name: "Hormuz", code: "HRZ", symbol: "scope", kind: .evolving,
                              modules: [Module(title: "Map", kind: .hazards)])

    private func later(_ hours: Double) -> Date { start.addingTimeInterval(hours * 3600) }

    private func rule(_ condition: AlertRule.Condition) -> AlertRule {
        AlertRule(condition: condition, createdAt: start)
    }

    private func development(_ id: String, _ status: DevelopmentStatus, at: Date) -> Development {
        Development(id: id, title: "Story " + id, status: status, score: 50, sourceNames: ["a"], itemIDs: [],
                    previousItemCount: 0, latestAt: at, keywords: [])
    }

    private func input(_ rule: AlertRule, _ developments: [Development] = [], threads: [StoryThread] = [],
                       first: Bool = false) -> AlertEvaluator.Input {
        let report = SitRep(boardID: board.id, createdAt: later(1), windowStart: start, headline: "",
                            assessment: "", developments: developments, marketNotes: [], watchNext: [],
                            newItemCount: 1, sourceCount: 1, origin: .rules)
        var input = AlertEvaluator.Input(rules: [rule], quotes: [:], board: board, report: report,
                                         isFirstLoad: first, now: later(2))
        input.threads = threads
        return input
    }

    private func thread(_ points: [(Double, Int, DevelopmentStatus)]) -> StoryThread {
        let made = points.map { (point: (Double, Int, DevelopmentStatus)) -> StoryPoint in
            StoryPoint(date: later(point.0), outletCount: point.1, status: point.2)
        }
        return StoryThread(id: "one", aliases: ["one", "renamed"], firstSeenAt: later(-1), lastSeenAt: later(1),
                           points: made, outlets: [], titles: [], itemIDs: [])
    }

    func testBoardUpdateCountsNewAndEscalatingOnce() {
        let update = rule(.boardUpdate(boardID: board.id))
        let found = [development("a", .new, at: later(1)), development("b", .escalating, at: later(1)),
                     development("c", .steady, at: later(1)), development("old", .new, at: later(-1))]
        XCTAssertTrue(AlertEvaluator.evaluate(input(update, found, first: true), memory: AlertMemory()).hits.isEmpty)
        let output = AlertEvaluator.evaluate(input(update, found), memory: AlertMemory())
        XCTAssertEqual(output.hits.map(\.title), ["Hormuz: 2 new stories"])
        XCTAssertEqual(output.hits.first?.detail, "Story a")
        XCTAssertTrue(AlertEvaluator.evaluate(input(update, found), memory: output.memory).hits.isEmpty)
    }

    func testStoryGrowthByTwo() {
        let follow = rule(.story(boardID: board.id, storyID: "renamed", title: "Tanker held"))
        let small = thread([(-1, 3, .steady), (1, 4, .steady)])
        XCTAssertTrue(AlertEvaluator.evaluate(input(follow, threads: [small]), memory: AlertMemory()).hits.isEmpty)
        let grown = thread([(-1, 3, .steady), (1, 5, .steady)])
        XCTAssertTrue(AlertEvaluator.evaluate(input(follow, threads: [grown], first: true), memory: AlertMemory()).hits.isEmpty)
        var output = AlertEvaluator.evaluate(input(follow, threads: [grown]), memory: AlertMemory())
        XCTAssertEqual(output.hits.map(\.title), ["Tanker held"])
        output = AlertEvaluator.evaluate(input(follow, threads: [grown]), memory: output.memory)
        XCTAssertTrue(output.hits.isEmpty)
        let more = thread([(-1, 3, .steady), (1, 7, .steady)])
        XCTAssertEqual(AlertEvaluator.evaluate(input(follow, threads: [more]), memory: output.memory).hits.count, 1)
    }

    func testStoryTurningEscalatingFiresOnce() {
        let follow = rule(.story(boardID: board.id, storyID: "one", title: "Tanker held"))
        let before = thread([(-1, 3, .escalating)])
        XCTAssertTrue(AlertEvaluator.evaluate(input(follow, threads: [before]), memory: AlertMemory()).hits.isEmpty)
        let turned = thread([(-1, 3, .steady), (1, 3, .escalating)])
        let output = AlertEvaluator.evaluate(input(follow, threads: [turned]), memory: AlertMemory())
        XCTAssertEqual(output.hits.count, 1)
        XCTAssertTrue(AlertEvaluator.evaluate(input(follow, threads: [turned]), memory: output.memory).hits.isEmpty)
    }

    func testQuakeThresholdAndOncePerItem() {
        func quake(_ id: String, _ magnitude: Double, at: Date) -> SignalItem {
            SignalItem(id: id, kind: .hazard, title: id, sourceID: "usgs", sourceName: "USGS",
                       publishedAt: at, magnitude: magnitude)
        }
        var check = input(rule(.quake(magnitude: 6)))
        check.items = [quake("big", 6.1, at: later(1)), quake("small", 5.9, at: later(1)), quake("old", 7, at: later(-1))]
        let output = AlertEvaluator.evaluate(check, memory: AlertMemory())
        XCTAssertEqual(output.hits.map(\.title), ["M 6.1 earthquake"])
        XCTAssertEqual(output.hits.first?.detail, "big")
        XCTAssertTrue(AlertEvaluator.evaluate(check, memory: output.memory).hits.isEmpty)
        check.isFirstLoad = true
        XCTAssertTrue(AlertEvaluator.evaluate(check, memory: AlertMemory()).hits.isEmpty)
    }

    func testTrafficOncePerDay() {
        var check = input(rule(.traffic(regionID: "hormuz")))
        check.traffic = ["hormuz": [TrafficFinding(id: "gps", text: "Jamming.", isUnusual: true),
                                    TrafficFinding(id: "vessels", text: "3 ships.")]]
        var output = AlertEvaluator.evaluate(check, memory: AlertMemory())
        XCTAssertEqual(output.hits.map(\.detail), ["Jamming."])
        output = AlertEvaluator.evaluate(check, memory: output.memory)
        XCTAssertTrue(output.hits.isEmpty)
        check.now = later(26)
        XCTAssertEqual(AlertEvaluator.evaluate(check, memory: output.memory).hits.count, 1)
        // Just made: what is showing now is not news.
        check.now = start.addingTimeInterval(60)
        XCTAssertTrue(AlertEvaluator.evaluate(check, memory: AlertMemory()).hits.isEmpty)
    }

    func testNewConditionsSurviveCoding() throws {
        let id = UUID()
        let conditions: [AlertRule.Condition] = [
            .boardUpdate(boardID: id), .story(boardID: id, storyID: "s", title: "T"),
            .quake(magnitude: 6.5), .traffic(regionID: "suez"),
        ]
        let rules = conditions.map { rule($0) }
        let data = try JSONEncoder().encode(rules)
        XCTAssertEqual(try JSONDecoder().decode([AlertRule].self, from: data), rules)
    }

    /// The shape rules already have on phones.
    func testSavedRuleStillLoads() throws {
        let json = """
        {"id":"11111111-1111-1111-1111-111111111111","isOn":true,"createdAt":820152000,
         "condition":{"storyReach":{"boardID":"22222222-2222-2222-2222-222222222222","outlets":3}}}
        """
        let saved = try JSONDecoder().decode(AlertRule.self, from: Data(json.utf8))
        XCTAssertEqual(saved.condition, .storyReach(boardID: UUID(uuidString: "22222222-2222-2222-2222-222222222222"), outlets: 3))
    }

    @MainActor
    func testBoardsToCheckAndToggle() {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tracking-" + UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = AlertStore(notifier: QuietCenter(), disk: DiskStore(folder: folder))
        let plain = ["A", "B", "C"].map { Board(name: $0, code: $0, symbol: "scope", kind: .standing, modules: []) }
        let boards = plain + [board]

        store.add(AlertRule(condition: .quake(magnitude: 6)))
        XCTAssertEqual(store.boardsToCheck(boards, selected: nil).map(\.name), ["Hormuz"])
        store.add(AlertRule(condition: .boardUpdate(boardID: plain[1].id)))
        XCTAssertTrue(store.toggleNotifying(.story(boardID: plain[2].id, storyID: "s", title: "T")))
        XCTAssertEqual(store.boardsToCheck(boards, selected: nil).map(\.name), ["B", "C", "Hormuz"])

        // The title does not count when matching a story.
        XCTAssertFalse(store.toggleNotifying(.story(boardID: plain[2].id, storyID: "s", title: "Renamed")))
        XCTAssertEqual(store.rules.count, 2)
    }
}
