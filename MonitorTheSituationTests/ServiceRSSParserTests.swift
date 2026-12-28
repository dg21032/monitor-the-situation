import XCTest
@testable import MonitorTheSituation

final class ServiceRSSParserTests: XCTestCase {
    private func source(_ address: String = "https://example.com/feed") throws -> FeedSource {
        let url = try XCTUnwrap(URL(string: address))
        return FeedSource(id: "test", name: "Test", url: url, category: .custom)
    }

    private func parse(_ xml: String, _ address: String = "https://example.com/feed") throws -> [SignalItem] {
        try RSSParser.parse(Data(xml.utf8), source: try source(address))
    }

    private func utc(_ text: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: text))
    }

    func testRSS2() throws {
        let xml = """
        <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/"><channel><title>Channel</title>
        <item>
          <title>Talks &amp;amp; terms &amp;#8217;agreed&amp;#x2019;</title>
          <link>https://example.com/a</link>
          <description><![CDATA[<p>First <b>bold</b>&nbsp;line.</p><p>Second</p>]]></description>
          <pubDate>Tue, 01 Sep 2026 10:30:00 GMT</pubDate>
          <media:content url="https://example.com/small.jpg" medium="image" width="100"/>
          <media:content url="https://example.com/big.jpg" medium="image" width="800"/>
        </item>
        </channel></rss>
        """
        let items = try parse(xml)
        XCTAssertEqual(items.count, 1)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.id, "https://example.com/a")
        XCTAssertEqual(item.title, "Talks & terms \u{2019}agreed\u{2019}")
        XCTAssertEqual(item.summary, "First bold line. Second")
        XCTAssertEqual(item.kind, .article)
        XCTAssertEqual(item.imageURL?.absoluteString, "https://example.com/big.jpg")
        XCTAssertEqual(item.publishedAt, try utc("2026-09-01T10:30:00Z"))
    }

    func testAtomYouTube() throws {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom" xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/">
          <title>Channel</title>
          <entry>
            <id>yt:video:abc123</id>
            <yt:videoId>abc123</yt:videoId>
            <title>Clip</title>
            <link rel="alternate" href="https://www.youtube.com/watch?v=abc123"/>
            <published>2026-09-01T10:30:00+00:00</published>
            <updated>2026-09-02T10:30:00+00:00</updated>
            <media:group>
              <media:title>Clip</media:title>
              <media:thumbnail url="https://i.ytimg.com/vi/abc123/hqdefault.jpg" width="480"/>
              <media:description>About the clip</media:description>
            </media:group>
          </entry>
        </feed>
        """
        let item = try XCTUnwrap(try parse(xml, "https://www.youtube.com/feeds/videos.xml?channel_id=x").first)
        XCTAssertEqual(item.kind, .video)
        XCTAssertEqual(item.id, "https://www.youtube.com/watch?v=abc123")
        XCTAssertEqual(item.summary, "About the clip")
        XCTAssertEqual(item.imageURL?.absoluteString, "https://i.ytimg.com/vi/abc123/hqdefault.jpg")
        XCTAssertEqual(item.publishedAt, try utc("2026-09-01T10:30:00Z"))
    }

    func testRDF() throws {
        let xml = """
        <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/" xmlns:dc="http://purl.org/dc/elements/1.1/">
          <channel rdf:about="https://example.com"><title>Channel</title></channel>
          <item rdf:about="https://example.com/b">
            <title>Story</title>
            <link>https://example.com/b</link>
            <dc:date>2026-09-01T10:30:00.500Z</dc:date>
          </item>
        </rdf:RDF>
        """
        let item = try XCTUnwrap(try parse(xml).first)
        XCTAssertEqual(item.title, "Story")
        XCTAssertEqual(item.publishedAt.timeIntervalSince(try utc("2026-09-01T10:30:00Z")), 0.5, accuracy: 0.01)
    }

    func testGoogleNewsOutlet() throws {
        let xml = """
        <rss version="2.0"><channel>
        <item>
          <title>Shipping slows - Reuters</title>
          <link>https://news.google.com/rss/articles/xyz</link>
          <description>&lt;a href="https://x"&gt;Shipping slows&lt;/a&gt;</description>
          <source url="https://www.reuters.com">Reuters</source>
        </item>
        </channel></rss>
        """
        let item = try XCTUnwrap(try parse(xml, "https://news.google.com/rss/search?q=a").first)
        XCTAssertEqual(item.title, "Shipping slows")
        XCTAssertEqual(item.sourceName, "Reuters")
        XCTAssertEqual(item.summary, "")
    }

    func testDateVariantsAndClamping() throws {
        let xml = """
        <rss version="2.0"><channel>
        <item><title>Offset</title><guid>1</guid><pubDate>Tue, 1 Sep 2026 06:30:00 -0400</pubDate></item>
        <item><title>No weekday</title><guid>2</guid><pubDate>01 Sep 2026 10:30 GMT</pubDate></item>
        <item><title>Future</title><guid>3</guid><pubDate>Fri, 01 Jan 2100 00:00:00 GMT</pubDate></item>
        <item><title>Undated</title><guid>4</guid></item>
        </channel></rss>
        """
        let start = Date.now
        let items = try parse(xml)
        XCTAssertEqual(items.count, 4)
        XCTAssertEqual(items[0].publishedAt, try utc("2026-09-01T10:30:00Z"))
        XCTAssertEqual(items[1].publishedAt, try utc("2026-09-01T10:30:00Z"))
        XCTAssertLessThanOrEqual(items[2].publishedAt, Date.now)
        XCTAssertGreaterThanOrEqual(items[3].publishedAt, start)
        XCTAssertEqual(items[0].id, "1")
    }

    func testEntitiesAndTruncation() {
        XCTAssertEqual(HTMLText.decodeEntities("A &amp; B &#65; &#x42; &bogus; & C"), "A & B A B &bogus; & C")
        let long = String(repeating: "word ", count: 200)
        XCTAssertLessThanOrEqual(HTMLText.truncated(long, to: 400).count, 400)
    }

    func testNotAFeedThrows() {
        XCTAssertThrowsError(try parse("<html><body>Nope</body></html>"))
    }

    func testSearchURLEncodesPlus() throws {
        let url = try XCTUnwrap(FeedClient.searchURL("C++ OR Rust"))
        XCTAssertTrue(url.absoluteString.contains("C%2B%2B"))
    }
}
