import Foundation

/// What could be read of an article without signing in.
struct ArticleText: Sendable, Equatable {
    enum Access: Sendable, Equatable { case full, subscribersOnly, unreadable }
    var access: Access
    /// Paragraphs separated by newlines. Empty unless access is full.
    var body: String = ""
    /// The description the outlet publishes for previews.
    var preview: String = ""
}

protocol ArticleProviding: Sendable {
    func article(at url: URL) async throws -> ArticleText
}

/// Reads an article page once, when the user opens it. Pages marked for subscribers are left alone.
struct ArticleClient: ArticleProviding {
    var http: HTTP = .shared
    static let bodyLimit = 6000

    /// Outlets that ask most readers to subscribe. Used for labels and for listing open outlets first.
    private static let subscriptionHosts = [
        "ft.com", "wsj.com", "nytimes.com", "bloomberg.com", "economist.com", "washingtonpost.com", "thetimes.com",
        "telegraph.co.uk", "barrons.com", "theinformation.com", "theathletic.com", "foreignpolicy.com", "foreignaffairs.com",
    ]

    static func usuallyNeedsSubscription(_ url: URL?) -> Bool {
        guard let host = url?.host()?.lowercased() else { return false }
        return subscriptionHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Google News links lead to a redirect page that holds no article.
    static func isRedirect(_ url: URL) -> Bool { url.host()?.lowercased() == "news.google.com" }

    func article(at url: URL) async throws -> ArticleText {
        guard !Self.isRedirect(url) else { return ArticleText(access: .unreadable) }
        let data = try await http.data(url)
        guard data.count < 6_000_000 else { return ArticleText(access: .unreadable) }
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return Self.extract(html)
    }

    static func extract(_ html: String) -> ArticleText {
        let preview = description(in: html)
        if isMarkedForSubscribers(html) { return ArticleText(access: .subscribersOnly, preview: preview) }
        let scope = matches("<article\\b[^>]*>(.*?)</article>", in: html).max { $0.count < $1.count } ?? html
        let cleaned = scope.replacingOccurrences(of: "(?is)<(script|style|noscript|figure|aside|nav|footer|form)\\b.*?</\\1>",
                                                 with: " ", options: .regularExpression)
        var body = ""
        for raw in matches("<p\\b[^>]*>(.*?)</p>", in: cleaned) {
            let text = plain(raw)
            guard text.count >= 40 else { continue }
            if body.count + text.count > bodyLimit { break }
            body += body.isEmpty ? text : "\n" + text
        }
        guard body.count >= 500 else { return ArticleText(access: .unreadable, preview: preview) }
        return ArticleText(access: .full, body: body, preview: preview)
    }

    /// The schema.org flag that publishers set on articles behind a paywall.
    static func isMarkedForSubscribers(_ html: String) -> Bool {
        html.range(of: "\"isAccessibleForFree\"\\s*:\\s*\"?false", options: [.regularExpression, .caseInsensitive]) != nil
            || html.range(of: "article:content_tier\"\\s+content=\"(locked|metered)", options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func description(in html: String) -> String {
        for tag in matches("(<meta\\b[^>]*>)", in: String(html.prefix(200_000))) {
            let lower = tag.lowercased()
            guard lower.contains("og:description") || lower.contains("name=\"description\"") else { continue }
            if let content = matches("content=\"([^\"]*)\"", in: tag).first { return plain(content) }
        }
        return ""
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let whole = NSRange(text.startIndex..., in: text)
        return expression.matches(in: text, range: whole).compactMap { (match: NSTextCheckingResult) -> String? in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    private static func plain(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&quot;": "\"", "&#39;": "'", "&#x27;": "'", "&apos;": "'", "&rsquo;": "\u{2019}", "&lsquo;": "\u{2018}",
                        "&rdquo;": "\u{201D}", "&ldquo;": "\u{201C}", "&#8217;": "\u{2019}", "&#8216;": "\u{2018}", "&#8220;": "\u{201C}",
                        "&#8221;": "\u{201D}", "&lt;": "<", "&gt;": ">", "&hellip;": "...", "&#8230;": "..."]
        for (entity, character) in entities { text = text.replacingOccurrences(of: entity, with: character) }
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        return text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
}
