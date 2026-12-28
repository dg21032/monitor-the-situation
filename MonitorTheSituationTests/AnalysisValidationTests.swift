import XCTest
@testable import MonitorTheSituation

final class AnalysisValidationTests: XCTestCase {
    private let prompt = "New items: 3. Brent is up 4.5% to 1,200."

    func testNumbersAreExtracted() {
        XCTAssertEqual(ModelWriter.numbers(in: "Up 4.5% to 1,200, then 3."), ["4.5", "1200", "3"])
    }

    func testNumbersFromPromptAreAccepted() {
        XCTAssertTrue(ModelWriter.isValid(headline: "Brent rises 4.5%", assessment: "There are 3 new items near 1200.",
                                          watchNext: [], prompt: prompt))
    }

    func testInventedNumberIsRejected() {
        XCTAssertFalse(ModelWriter.isValid(headline: "Brent rises", assessment: "It could reach 90.",
                                           watchNext: [], prompt: prompt))
        XCTAssertFalse(ModelWriter.isValid(headline: "Brent rises", assessment: "Prices are up.",
                                           watchNext: ["A move of 7%"], prompt: prompt))
    }

    func testLengthAndEmptinessLimits() {
        XCTAssertFalse(ModelWriter.isValid(headline: "", assessment: "Text.", watchNext: [], prompt: prompt))
        XCTAssertFalse(ModelWriter.isValid(headline: String(repeating: "a", count: 121), assessment: "Text.",
                                           watchNext: [], prompt: prompt))
        XCTAssertFalse(ModelWriter.isValid(headline: "Head", assessment: "Text.",
                                           watchNext: ["a", "b", "c", "d"], prompt: prompt))
    }
}
