import Foundation

struct FeedSource: Identifiable, Codable, Hashable, Sendable {
    enum Category: String, Codable, CaseIterable, Identifiable, Sendable {
        case world = "World", markets = "Markets", technology = "Technology", defense = "Defense"
        case science = "Science", video = "Video", custom = "Custom"
        var id: String { rawValue }
    }
    var id: String
    var name: String
    var url: URL
    var category: Category
    /// 0.5...1.5. Raises or lowers this outlet's weight in scoring.
    var weight: Double = 1.0
}

enum SourceCatalog {
    /// Stands for every feed the user added.
    static let allCustom = "custom-all"

    /// US government agencies, whose own work is in the public domain.
    static let open: [FeedSource] = [
        make("fed-press", "Federal Reserve", "https://www.federalreserve.gov/feeds/press_all.xml", .markets),
        make("bea-news", "Bureau of Economic Analysis", "https://apps.bea.gov/rss/rss.xml", .markets),
        make("eia-today", "Energy Information Administration", "https://www.eia.gov/rss/todayinenergy.xml", .markets),
        make("cftc-press", "CFTC", "https://www.cftc.gov/RSS/RSSGP/rssgp.xml", .markets),
        make("dod-news", "US Defense Department", "https://www.defense.gov/DesktopModules/ArticleCS/RSS.ashx?ContentType=1&Site=945", .defense),
        make("nasa-news", "NASA", "https://www.nasa.gov/feed/", .science),
        make("noaa-news", "NOAA", "https://www.noaa.gov/rss.xml", .science),
        make("nhc-atlantic", "National Hurricane Center", "https://www.nhc.noaa.gov/index-at.xml", .science),
        make("nist-news", "NIST", "https://www.nist.gov/news-events/news/rss.xml", .technology),
    ]

    #if STORE_EDITION
    static let builtIn: [FeedSource] = open
    #else
    static let builtIn: [FeedSource] = outlets + open

    private static let outlets: [FeedSource] = [
        make("bbc-world", "BBC World", "https://feeds.bbci.co.uk/news/world/rss.xml", .world),
        make("nyt-world", "NYT World", "https://rss.nytimes.com/services/xml/rss/nyt/World.xml", .world),
        make("guardian-world", "The Guardian", "https://www.theguardian.com/world/rss", .world),
        make("aljazeera", "Al Jazeera", "https://www.aljazeera.com/xml/rss/all.xml", .world),
        make("npr-news", "NPR", "https://feeds.npr.org/1001/rss.xml", .world),
        make("dw-top", "DW", "https://rss.dw.com/rdf/rss-en-top", .world),
        make("cnbc-top", "CNBC", "https://www.cnbc.com/id/100003114/device/rss/rss.html", .markets),
        make("nyt-business", "NYT Business", "https://rss.nytimes.com/services/xml/rss/nyt/Business.xml", .markets),
        make("marketwatch", "MarketWatch", "https://feeds.content.dowjones.io/public/rss/mw_topstories", .markets),
        make("ars", "Ars Technica", "https://feeds.arstechnica.com/arstechnica/index", .technology),
        make("verge", "The Verge", "https://www.theverge.com/rss/index.xml", .technology),
        make("hn", "Hacker News", "https://hnrss.org/frontpage", .technology),
        make("defensenews", "Defense News", "https://www.defensenews.com/arc/outboundfeeds/rss/?outputType=xml", .defense),
        make("breakingdefense", "Breaking Defense", "https://breakingdefense.com/feed/", .defense),
        make("spacenews", "SpaceNews", "https://spacenews.com/feed/", .science),
        make("yt-aljazeera", "Al Jazeera Video", "https://www.youtube.com/feeds/videos.xml?channel_id=UCNye-wNBqNL5ZzHSJj3l8Bg", .video),
        make("yt-bbc", "BBC News Video", "https://www.youtube.com/feeds/videos.xml?channel_id=UC16niRr50-MSBwiO3YDb3RA", .video),
        make("yt-dw", "DW Video", "https://www.youtube.com/feeds/videos.xml?channel_id=UCknLrEdhRCp1aegoMqRaCZg", .video),
    ]
    #endif

    private static func make(_ id: String, _ name: String, _ url: String, _ category: FeedSource.Category) -> FeedSource {
        FeedSource(id: id, name: name, url: URL(string: url)!, category: category)
    }
}
