import Foundation

/// Reads RSS 2.0, RSS 1.0 (RDF) and Atom, including YouTube channel feeds.
enum RSSParser {
    static func parse(_ data: Data, source: FeedSource) throws -> [SignalItem] {
        let delegate = FeedXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        let succeeded = parser.parse()
        // A feed that breaks halfway still gives up the entries read before the fault.
        if delegate.entries.isEmpty && (!succeeded || !delegate.isFeed) {
            throw ServiceError.decoding
        }

        let now = Date.now
        let dates = FeedDateParser()
        var seen = Set<String>()
        var items: [SignalItem] = []
        for entry in delegate.entries {
            guard let item = makeItem(entry, source: source, dates: dates, now: now),
                  seen.insert(item.id).inserted else { continue }
            items.append(item)
        }
        return items
    }

    private static func makeItem(_ entry: FeedEntry, source: FeedSource, dates: FeedDateParser, now: Date) -> SignalItem? {
        let isGoogleNews = source.url.host() == "news.google.com"
        let videoID = entry.first(["yt:videoId"])
        let isVideo = videoID != nil || (source.url.host()?.hasSuffix("youtube.com") ?? false)

        var title = HTMLText.plain(entry.first(["title", "media:title"]) ?? "")
        var sourceName = source.name
        if isGoogleNews, let raw = entry.first(["source"]) {
            let outlet = HTMLText.plain(raw)
            if !outlet.isEmpty {
                sourceName = outlet
                let suffix = " - " + outlet
                if title.hasSuffix(suffix) { title = String(title.dropLast(suffix.count)) }
            }
        }
        guard !title.isEmpty else { return nil }

        var link = entry.first(["link"]) ?? entry.atomLink
        if link == nil, let videoID { link = "https://www.youtube.com/watch?v=" + videoID }
        let identifier = link ?? entry.first(["guid", "id"]) ?? entry.about ?? "\(source.id)|\(title)"
        let url = webURL(link ?? entry.first(["guid", "id"]))

        // Google News descriptions only repeat the headline and outlet as links.
        let rawSummary = isGoogleNews ? "" : (entry.first(["description", "summary", "media:description", "content:encoded", "content"]) ?? "")
        let summary = HTMLText.truncated(HTMLText.plain(rawSummary), to: 400)

        let dateText = entry.first(["pubDate", "published", "dc:date", "issued", "updated"])
        let date = dateText.flatMap { dates.date(from: $0) } ?? now

        return SignalItem(id: identifier, kind: isVideo ? .video : .article, title: title, summary: summary,
                          url: url, sourceID: source.id, sourceName: sourceName,
                          publishedAt: min(date, now), imageURL: webURL(entry.imageAddress))
    }

    private static func webURL(_ text: String?) -> URL? {
        guard var address = text else { return nil }
        if address.hasPrefix("//") { address = "https:" + address }
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
    }
}

// MARK: - XML

private struct FeedEntry {
    /// First non-empty value of each child element.
    var fields: [String: String] = [:]
    var atomLink: String?
    var about: String?
    var contentImage: String?
    var contentImageWidth = -1
    var thumbnail: String?
    var enclosureImage: String?

    var imageAddress: String? { contentImage ?? thumbnail ?? enclosureImage }

    func first(_ names: [String]) -> String? {
        for name in names {
            if let value = fields[name] { return value }
        }
        return nil
    }
}

private final class FeedXMLDelegate: NSObject, XMLParserDelegate {
    private(set) var entries: [FeedEntry] = []
    private(set) var isFeed = false

    private var entry: FeedEntry?
    private var stack: [String] = []
    /// Stack depth of the element whose text is being collected.
    private var captureDepth: Int?
    private var buffer = ""

    private static let textFields: Set<String> = [
        "title", "link", "guid", "id", "description", "summary", "content", "content:encoded",
        "pubDate", "published", "updated", "issued", "dc:date", "source", "yt:videoId",
        "media:title", "media:description",
    ]

    private static func normalized(_ name: String) -> String {
        name.hasPrefix("atom:") ? String(name.dropFirst(5)) : name
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = Self.normalized(elementName)
        let parent = stack.last ?? ""
        if stack.isEmpty { isFeed = name == "rss" || name == "rdf:RDF" || name == "feed" }
        stack.append(name)

        if entry == nil {
            if name == "item" || name == "entry" {
                entry = FeedEntry()
                entry?.about = attributeDict["rdf:about"]
            }
            return
        }
        if captureDepth != nil {
            buffer += " "
            return
        }
        readAttributes(name, attributeDict)

        let isDirectChild = parent == "item" || parent == "entry"
        let isMediaChild = parent == "media:group" || parent == "media:content"
        if Self.textFields.contains(name) && (isDirectChild || isMediaChild) {
            captureDepth = stack.count
            buffer = ""
        }
    }

    private func readAttributes(_ name: String, _ attributes: [String: String]) {
        switch name {
        case "link":
            let relation = attributes["rel"] ?? "alternate"
            if relation == "alternate", entry?.atomLink == nil, let href = attributes["href"], !href.isEmpty {
                entry?.atomLink = href
            }
        case "media:content":
            guard let address = attributes["url"], isImage(attributes) else { return }
            let width = Int(attributes["width"] ?? "") ?? 0
            if width > (entry?.contentImageWidth ?? -1) {
                entry?.contentImage = address
                entry?.contentImageWidth = width
            }
        case "media:thumbnail":
            if entry?.thumbnail == nil { entry?.thumbnail = attributes["url"] }
        case "enclosure":
            if entry?.enclosureImage == nil, attributes["type"]?.hasPrefix("image/") == true {
                entry?.enclosureImage = attributes["url"]
            }
        default:
            break
        }
    }

    private func isImage(_ attributes: [String: String]) -> Bool {
        if let medium = attributes["medium"] { return medium == "image" }
        if let type = attributes["type"] { return type.hasPrefix("image/") }
        return true
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if captureDepth != nil { buffer += string }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if captureDepth != nil { buffer += String(decoding: CDATABlock, as: UTF8.self) }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        let name = Self.normalized(elementName)
        if let depth = captureDepth, depth == stack.count {
            let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty && entry?.fields[name] == nil { entry?.fields[name] = value }
            captureDepth = nil
            buffer = ""
        }
        if !stack.isEmpty { stack.removeLast() }
        if captureDepth == nil, name == "item" || name == "entry", let finished = entry {
            entries.append(finished)
            entry = nil
        }
    }
}

// MARK: - Text

enum HTMLText {
    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "ndash": "\u{2013}", "mdash": "\u{2014}", "hellip": "\u{2026}",
        "lsquo": "\u{2018}", "rsquo": "\u{2019}", "ldquo": "\u{201C}", "rdquo": "\u{201D}",
        "copy": "\u{00A9}", "reg": "\u{00AE}", "trade": "\u{2122}", "euro": "\u{20AC}",
        "pound": "\u{00A3}", "deg": "\u{00B0}", "eacute": "\u{00E9}", "bull": "\u{2022}",
    ]

    /// Tags removed, entities decoded, whitespace collapsed.
    static func plain(_ html: String) -> String {
        var text = html
        let patterns: [(String, String)] = [
            ("(?is)<(script|style)\\b.*?</\\1\\s*>", " "),
            ("(?i)</?(a|b|i|u|em|strong|span|sup|sub|small|abbr|cite|mark)(\\s[^>]*)?/?>", ""),
            ("<[A-Za-z/!][^>]*>", " "),
        ]
        for (pattern, replacement) in patterns {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return decodeEntities(text)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var rest = Substring(text)
        while let ampersand = rest.firstIndex(of: "&") {
            result += rest[..<ampersand]
            let body = rest[rest.index(after: ampersand)...]
            if let semicolon = body.prefix(12).firstIndex(of: ";"),
               let decoded = entity(String(body[..<semicolon])) {
                result += decoded
                rest = body[body.index(after: semicolon)...]
            } else {
                result += "&"
                rest = body
            }
        }
        result += rest
        return result
    }

    private static func entity(_ name: String) -> String? {
        if let value = named[name] { return value }
        guard name.hasPrefix("#") else { return nil }
        let digits = name.dropFirst()
        let code: UInt32?
        if digits.hasPrefix("x") || digits.hasPrefix("X") {
            code = UInt32(digits.dropFirst(), radix: 16)
        } else {
            code = UInt32(digits, radix: 10)
        }
        guard let code, let scalar = Unicode.Scalar(code) else { return nil }
        return String(Character(scalar))
    }

    /// Cuts at a word boundary and marks the cut.
    static func truncated(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }
        var head = text.prefix(limit - 1)
        if let space = head.lastIndex(of: " ") { head = head[..<space] }
        return String(head) + "\u{2026}"
    }
}

// MARK: - Dates

/// Not shared between threads: each parse makes its own.
private final class FeedDateParser {
    private let rfc822: [DateFormatter]
    private let other: [DateFormatter]
    private let iso = ISO8601DateFormatter()
    private let isoFractional = ISO8601DateFormatter()

    init() {
        func formatter(_ format: String) -> DateFormatter {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = format
            return formatter
        }
        rfc822 = ["d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss zzz",
                  "d MMM yyyy HH:mm Z", "d MMM yyyy HH:mm zzz"].map(formatter)
        other = ["yyyy-MM-dd'T'HH:mm:ssZZZZZ", "yyyy-MM-dd'T'HH:mmZZZZZ",
                 "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd"].map(formatter)
        iso.formatOptions = [.withInternetDateTime]
        isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func date(from text: String) -> Date? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only year-first text goes to the ISO readers, which can misread RFC 822.
        if value.prefix(4).allSatisfy({ $0.isNumber }) {
            if let date = iso.date(from: value) ?? isoFractional.date(from: value) { return date }
            for formatter in other {
                if let date = formatter.date(from: value) { return date }
            }
            return nil
        }
        // RFC 822: the weekday is optional and sometimes wrong, so it is dropped.
        var body = value
        if let comma = body.firstIndex(of: ",") { body = String(body[body.index(after: comma)...]) }
        var parts = body.split(separator: " ").map(String.init)
        guard parts.count >= 4 else { return nil }
        if parts[2].count == 2 { parts[2] = "20" + parts[2] }
        if parts.last == "UT" { parts[parts.count - 1] = "GMT" }
        let joined = parts.joined(separator: " ")
        for formatter in rfc822 {
            if let date = formatter.date(from: joined) { return date }
        }
        return nil
    }
}
