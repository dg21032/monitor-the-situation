import XCTest
@testable import MonitorTheSituation

final class CalendarTests: XCTestCase {
    private func utc(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text) ?? .distantPast
    }

    private func ics(_ events: [String]) -> Data {
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0",
                     "BEGIN:VTIMEZONE", "TZID:US-Eastern", "BEGIN:STANDARD", "DTSTART:19671029T020000",
                     "END:STANDARD", "END:VTIMEZONE"]
        for event in events {
            lines += ["BEGIN:VEVENT", event, "UID:x", "END:VEVENT"]
        }
        lines.append("END:VCALENDAR")
        return Data(lines.joined(separator: "\r\n").utf8)
    }

    private func entry(_ start: String, _ summary: String) -> String {
        "DTSTART;TZID=US-Eastern:\(start)\r\nSUMMARY:\(summary)"
    }

    private func sample(_ title: String, _ date: Date, hasTime: Bool = true) -> EconomicEvent {
        EconomicEvent(id: "\(title)\(date.timeIntervalSince1970)", title: title, source: "BLS", date: date,
                      hasTime: hasTime, importance: .low, url: nil)
    }

    func testFoldedLinesAndEscapes() throws {
        let events = try CalendarClient.decodeBLS(ics([
            entry("20260107T100000", "Job Openings and Labor\r\n  Turnover Survey"),
            entry("20260108T083000", "Productivity\\, Costs\\; and M\r\n\tore"),
        ]))
        XCTAssertEqual(events.map(\.title), ["Job openings (JOLTS)", "Productivity, Costs; and More"])
        XCTAssertEqual(events.first?.importance, .medium)
    }

    func testEasternTimeAcrossDaylightSaving() throws {
        let events = try CalendarClient.decodeBLS(ics([
            entry("20260306T083000", "Employment Situation"),
            entry("20260403T083000", "Employment Situation"),
        ]))
        XCTAssertEqual(events.map(\.date), [utc("2026-03-06T13:30:00Z"), utc("2026-04-03T12:30:00Z")])
        XCTAssertTrue(events.allSatisfy { $0.hasTime })
    }

    func testStateAndMetroReleasesAreDropped() throws {
        let events = try CalendarClient.decodeBLS(ics([
            entry("20260121T100000", "State Employment and Unemployment"),
            entry("20260128T100000", "Metropolitan Area Employment and Unemployment"),
            entry("20260113T083000", "Consumer Price Index"),
        ]))
        XCTAssertEqual(events.map(\.title), ["CPI inflation (Consumer Price Index)"])
        XCTAssertFalse(CalendarClient.isLocal("United States International Trade"))
    }

    func testBEASkipsTheStringMember() throws {
        let json = """
        {"file_last_updated": "2026-12-01",
         "Personal Income and Outlays": {"release_dates": ["2026-01-30T13:30:00+00:00"]},
         "Gross Domestic Product by State": {"release_dates": ["2026-03-27T12:30:00+00:00"]}}
        """
        let events = try CalendarClient.decodeBEA(Data(json.utf8))
        XCTAssertEqual(events.map(\.title), ["PCE inflation (Personal Income and Outlays)"])
        XCTAssertEqual(events.first?.date, utc("2026-01-30T13:30:00Z"))
        XCTAssertEqual(events.first?.importance, .high)
    }

    func testFedDaysAndTimes() {
        XCTAssertEqual(CalendarClient.fedDays("9"), [9])
        XCTAssertEqual(CalendarClient.fedDays("3, 10, 17"), [3, 10, 17])
        XCTAssertEqual(CalendarClient.fedTime("2:00 p.m.")?.hour, 14)
        XCTAssertEqual(CalendarClient.fedTime("12:30 p.m.")?.hour, 12)
        XCTAssertEqual(CalendarClient.fedTime("10:05 a.m.")?.minute, 5)
        XCTAssertNil(CalendarClient.fedTime(""))
    }

    func testFedFiltersAndMergesTwoDayMeeting() throws {
        let json = """
        {"events": [
         {"title":"FOMC Meeting","time":"","month":"2026-01","days":"27","type":"FOMC"},
         {"title":"FOMC Meeting","time":"2:00 p.m.","month":"2026-01","days":"28","type":"FOMC"},
         {"title":"Beige Book","time":"2:00 p.m.","month":"2026-01","days":"14","type":"Beige"},
         {"title":"Speech - Chair Powell","time":"","month":"2026-01","days":"15","type":"Speeches"},
         {"title":"Speech - Vice Chair Jefferson","time":"","month":"2026-01","days":"16","type":"Speeches"},
         {"title":"H.4.1","time":"4:30 p.m.","month":"2026-01","days":"8, 15","type":"Statistical"}
        ]}
        """
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(json.utf8))
        let events = try CalendarClient.decodeFed(data).sorted { $0.date < $1.date }
        XCTAssertEqual(events.map(\.title), ["Beige Book", "Speech - Chair Powell", "Fed rate decision (FOMC meeting)"])
        XCTAssertEqual(events.map(\.hasTime), [true, false, true])
        XCTAssertEqual(events.last?.date, utc("2026-01-28T19:00:00Z"))
    }

    func testFedMeetingListedAsOneEntryWithTwoDays() throws {
        let json = """
        [{"title":"FOMC Meeting","time":"2:00 p.m.","month":"2026-03","days":"17, 18","type":"FOMC"}]
        """
        let events = try CalendarClient.decodeFed(Data(json.utf8))
        XCTAssertEqual(events.map(\.date), [utc("2026-03-18T18:00:00Z")])
    }

    func testImportance() {
        XCTAssertEqual(CalendarClient.importance(of: "Employment Situation"), .high)
        XCTAssertEqual(CalendarClient.importance(of: "Employment Situation of Veterans"), .low)
        XCTAssertEqual(CalendarClient.importance(of: "Gross Domestic Product"), .high)
        XCTAssertEqual(CalendarClient.importance(of: "FOMC Press Conference"), .high)
        XCTAssertEqual(CalendarClient.importance(of: "FOMC Minutes"), .medium)
        XCTAssertEqual(CalendarClient.importance(of: "Producer Price Index"), .medium)
        XCTAssertEqual(CalendarClient.importance(of: "Usual Weekly Earnings"), .low)
    }

    func testRepeatsAndWindow() throws {
        let noon = utc("2026-05-05T16:00:00Z")
        let morning = utc("2026-05-05T12:30:00Z")
        let early = utc("2026-04-01T12:30:00Z")
        let late = utc("2026-09-01T12:30:00Z")
        let events = try CalendarClient.combine(
            [.success([sample("A", noon, hasTime: false), sample("A", morning), sample("B", early), sample("C", late)])],
            from: utc("2026-05-01T00:00:00Z"), to: utc("2026-06-01T00:00:00Z"))
        XCTAssertEqual(events.map(\.title), ["A"])
        XCTAssertEqual(events.first?.hasTime, true)
    }

    func testOneSourceFailing() throws {
        let date = utc("2026-05-05T12:30:00Z")
        let events = try CalendarClient.combine(
            [.failure(ServiceError.badStatus(403)), .success([sample("A", date)])],
            from: .distantPast, to: .distantFuture)
        XCTAssertEqual(events.count, 1)
        XCTAssertThrowsError(try CalendarClient.combine(
            [.failure(ServiceError.offline), .failure(ServiceError.decoding)],
            from: .distantPast, to: .distantFuture))
    }
}
