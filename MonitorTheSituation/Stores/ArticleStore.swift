import Foundation
import Observation

/// Summaries of the articles opened in this session. Article text is not kept.
@MainActor
@Observable
final class ArticleStore {
    struct Entry: Equatable {
        enum Basis: Equatable { case article, previewOnly, subscribersOnly }
        var basis: Basis
        var summary: ArticleSummary?
        var preview: String
        /// Why the model gave no summary, for debugging.
        var problem: String?
    }

    private(set) var entries: [String: Entry] = [:]
    @ObservationIgnored private var loading: Set<String> = []
    @ObservationIgnored private let client: any ArticleProviding
    @ObservationIgnored private let summarizer: any ArticleSummarizing

    init(client: any ArticleProviding, summarizer: any ArticleSummarizing) {
        self.client = client
        self.summarizer = summarizer
    }

    func load(_ item: SignalItem) async {
        guard entries[item.id] == nil, loading.insert(item.id).inserted else { return }
        defer { loading.remove(item.id) }
        var text = ArticleText(access: .unreadable)
        if let url = item.url, let loaded = try? await client.article(at: url) { text = loaded }
        if Task.isCancelled { return }
        let preview = Self.preview(item: item, page: text.preview)
        var entry = Entry(basis: text.access == .subscribersOnly ? .subscribersOnly : .previewOnly, summary: nil, preview: preview)
        if text.access == .full {
            entry.basis = .article
            do {
                entry.summary = try await summarizer.summary(title: item.title, body: text.body)
            } catch {
                entry.problem = String(describing: error)
            }
            if Task.isCancelled { return }
        }
        entries[item.id] = entry
    }

    /// The longer of the feed's text and the page's own description, unless it only repeats the title.
    static func preview(item: SignalItem, page: String) -> String {
        let best = page.count > item.summary.count ? page : item.summary
        return best.lowercased().hasPrefix(item.title.lowercased()) && best.count < item.title.count + 40 ? "" : best
    }
}
