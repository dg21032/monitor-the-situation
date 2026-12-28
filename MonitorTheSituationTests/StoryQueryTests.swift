import XCTest
@testable import MonitorTheSituation

final class StoryQueryTests: XCTestCase {
    private func suggest(_ titles: [String]) -> StoryQuery {
        StoryQuery.suggest(title: titles[0], titles: titles)
    }

    func testSharedPhrase() {
        let query = suggest(["Iran seizes tanker in Strait of Hormuz",
                             "Tanker seized in Strait of Hormuz, officials say",
                             "US condemns Iran's tanker seizure in the Strait of Hormuz"])
        XCTAssertEqual(query, StoryQuery(search: "Strait of Hormuz seizes", subject: "Strait of Hormuz"))
    }

    func testPhraseKeepsNumbersInside() {
        let query = suggest(["Boeing 737 Max grounded after door plug blows out",
                             "FAA grounds Boeing 737 Max 9 jets",
                             "Boeing shares slide as 737 Max jets grounded"])
        XCTAssertEqual(query, StoryQuery(search: "Boeing 737 Max grounded", subject: "Boeing 737 Max"))
    }

    func testSingleTitleFallsBackToWord() {
        let query = suggest(["Iran seizes tanker near Hormuz"])
        XCTAssertEqual(query, StoryQuery(search: "Iran seizes tanker", subject: "Iran"))
    }

    func testNoStems() {
        let query = suggest(["Fed holds interest rates steady",
                             "Federal Reserve holds rates, signals cuts",
                             "Fed leaves interest rates unchanged"])
        XCTAssertEqual(query, StoryQuery(search: "Fed rates holds", subject: "Fed"))
    }

    func testNoPossessivesOrQuotes() {
        let korea = suggest(["South Korea's president declares martial law",
                             "Martial law declared in South Korea",
                             "South Korea martial law: what we know"])
        XCTAssertEqual(korea, StoryQuery(search: "South Korea martial", subject: "South Korea"))
        let agents = suggest(["OpenAI says \u{2018}agents\u{2019} are coming for office work"])
        XCTAssertEqual(agents, StoryQuery(search: "OpenAI agents coming", subject: "OpenAI"))
    }

    func testPhraseDoesNotCrossPunctuation() {
        let query = suggest(["Port strike: dockworkers walk out, or talks resume?",
                             "Dockworkers strike shuts East Coast ports"])
        XCTAssertEqual(query, StoryQuery(search: "Port strike dockworkers", subject: "Port"))
    }

    func testNothingLeftUsesTitle() {
        XCTAssertEqual(suggest(["The latest"]), StoryQuery(search: "The latest", subject: "The latest"))
    }

    func testFollowingBoardUsesSubjectForStrictMatches() {
        let query = StoryQuery(search: "Red Sea shipping attack", subject: "Red Sea shipping")
        let board = BoardTemplates.following(name: "Red Sea", query: query, note: "Split from Favorites on 28 Dec.")
        XCTAssertEqual(board.kind, .evolving)
        XCTAssertEqual(board.trackedTerms, [query.subject])
        XCTAssertEqual(board.modules.first { $0.kind == .situation }?.config.query, query.search)
        XCTAssertEqual(board.modules.first { $0.kind == .volume }?.config.query, query.subject)
        XCTAssertEqual(board.modules.first { $0.kind == .media }?.config.query, query.subject)
        XCTAssertEqual(board.modules.first { $0.kind == .notes }?.config.note, "Split from Favorites on 28 Dec.")
    }
}
