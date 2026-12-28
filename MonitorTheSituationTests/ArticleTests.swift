import XCTest
@testable import MonitorTheSituation

final class ArticleTests: XCTestCase {
    private let paragraph = "<p>Officials said on Monday that 12 ships had been turned back near the strait &amp; two were damaged.</p>"

    func testReadsAnOpenArticle() {
        let html = "<html><head><meta property=\"og:description\" content=\"A short &quot;preview&quot;\"></head><body><p>Menu text that is long enough to look like a paragraph.</p><article><script>var p = '<p>no</p>'</script>"
            + String(repeating: paragraph, count: 8) + "</article></body></html>"
        let text = ArticleClient.extract(html)
        XCTAssertEqual(text.access, .full)
        XCTAssertEqual(text.preview, "A short \"preview\"")
        XCTAssertTrue(text.body.contains("strait & two"))
        XCTAssertFalse(text.body.contains("Menu"))
    }

    func testLeavesSubscriberArticlesAlone() {
        let html = "<script type=\"application/ld+json\">{\"isAccessibleForFree\": false}</script><article>" + String(repeating: paragraph, count: 8) + "</article>"
        XCTAssertEqual(ArticleClient.extract(html).access, .subscribersOnly)
        XCTAssertEqual(ArticleClient.extract(html).body, "")
    }

    func testShortPagesAreUnreadable() {
        XCTAssertEqual(ArticleClient.extract(paragraph).access, .unreadable)
    }

    func testSummaryDropsNumbersTheArticleDoesNotHave() {
        let summary = ArticleSummarizer.checked(gist: "12 ships turned back.", points: ["Two were damaged.", "Oil rose 9 percent."], source: "12 ships turned back, two damaged")
        XCTAssertEqual(summary?.points, ["Two were damaged."])
        XCTAssertNil(ArticleSummarizer.checked(gist: "13 ships turned back.", points: [], source: "12 ships"))
        let rescued = ArticleSummarizer.checked(gist: "13 ships.", points: ["12 ships turned back.", "Two hit."], source: "12 ships")
        XCTAssertEqual(rescued?.gist, "12 ships turned back.")
    }

    func testSubscriptionHosts() {
        XCTAssertTrue(ArticleClient.usuallyNeedsSubscription(URL(string: "https://www.ft.com/content/1")))
        XCTAssertFalse(ArticleClient.usuallyNeedsSubscription(URL(string: "https://www.soft.com/1")))
    }
}
