import SafariServices
import SwiftUI

/// One article: what it says, who else covers it, and ways to read it.
struct ArticleView: View {
    let item: SignalItem

    @Environment(ArticleStore.self) private var articles
    @Environment(FeedStore.self) private var feed
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var reader: ReaderPage?

    init(item: SignalItem) {
        self.item = item
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.gutter) {
                    header
                    summary
                    actions
                    coverage
                }
                .padding(Theme.gutter)
                .frame(maxWidth: 700, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Article")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let url = item.url {
                    ToolbarItem(placement: .topBarLeading) { ShareLink(item: url) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await articles.load(item) }
        .sheet(item: $reader) { page in
            ReaderSheet(url: page.url).ignoresSafeArea()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.title)
                .font(.mtsTitle)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("\(item.sourceName), \(item.publishedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.mtsData)
                .foregroundStyle(Theme.muted)
        }
    }

    @ViewBuilder private var summary: some View {
        if let entry = articles.entries[item.id] {
            VStack(alignment: .leading, spacing: Theme.gap) {
                if let summary = entry.summary {
                    title("Summary")
                    Text(summary.gist).font(.mtsBody).foregroundStyle(Theme.ink)
                    ForEach(summary.points, id: \.self) { point in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Rectangle().fill(Theme.muted).frame(width: 5, height: 5).accessibilityHidden(true)
                            Text(point).font(.mtsBody).foregroundStyle(Theme.ink)
                        }
                    }
                } else if !entry.preview.isEmpty {
                    title("From the outlet")
                    Text(entry.preview).font(.mtsBody).foregroundStyle(Theme.ink)
                }
                note(basis(entry))
            }
        } else {
            HStack(spacing: 8) {
                ProgressView()
                Text("Reading the article").font(.mtsBody).foregroundStyle(Theme.muted)
            }
        }
    }

    private func basis(_ entry: ArticleStore.Entry) -> String {
        if entry.summary != nil { return "Written on this phone from the article. It can be wrong, so check anything important." }
        switch entry.basis {
        case .article:
            #if DEBUG
            if let problem = entry.problem { return "Model error: \(problem.prefix(200))" }
            #endif
            return ArticleSummarizer.isAvailable ? "No reliable summary could be written for this one."
                : "Summaries need Apple Intelligence, and model analysis turned on in Settings."
        case .subscribersOnly:
            return "The full article is for subscribers, so there is no summary."
        case .previewOnly:
            if ArticleClient.usuallyNeedsSubscription(item.url) { return "This outlet usually needs a subscription, so there is no summary." }
            return "The article text could not be read here, so there is no summary."
        }
    }

    @ViewBuilder private var actions: some View {
        if let url = item.url {
            VStack(alignment: .leading, spacing: Theme.gap) {
                HStack(spacing: Theme.gap) {
                    Button("Open article") { openURL(url) }
                        .buttonStyle(SquareButtonStyle(isOn: true))
                    if url.scheme == "https" || url.scheme == "http" {
                        Button("Reader view") { reader = ReaderPage(url: url) }
                            .buttonStyle(SquareButtonStyle())
                    }
                }
                note("Opens in the outlet's app or your browser, where your subscriptions work.")
            }
        }
    }

    @ViewBuilder private var coverage: some View {
        let others = related
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                title("Same story elsewhere").padding(.bottom, 6)
                ForEach(others) { other in
                    Hairline()
                    Button {
                        if let url = other.url { openURL(url) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(other.title)
                                .font(.mtsBody)
                                .foregroundStyle(Theme.ink)
                                .multilineTextAlignment(.leading)
                            Text(source(other)).font(.mtsCaption).foregroundStyle(Theme.muted)
                        }
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(.isLink)
                }
            }
        }
    }

    private func source(_ other: SignalItem) -> String {
        let base = "\(other.sourceName), \(Fmt.age(other.publishedAt))"
        return ArticleClient.usuallyNeedsSubscription(other.url) ? base + ", usually needs a subscription" : base
    }

    /// One article per other outlet in the same story, open outlets first.
    private var related: [SignalItem] {
        for state in feed.states.values {
            guard let story = state.reports.lazy.flatMap(\.developments).first(where: { $0.itemIDs.contains(item.id) }) else { continue }
            let ids = Set(story.itemIDs)
            var outlets: Set<String> = [item.sourceName]
            let found = state.items.filter { (other: SignalItem) -> Bool in
                ids.contains(other.id) && other.url != nil && outlets.insert(other.sourceName).inserted
            }
            let open = found.filter { !ArticleClient.usuallyNeedsSubscription($0.url) }
            let closed = found.filter { ArticleClient.usuallyNeedsSubscription($0.url) }
            return Array((open + closed).prefix(8))
        }
        return []
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.mtsHeadline).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.mtsCaption).foregroundStyle(Theme.muted)
    }
}

private struct ReaderPage: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Safari's own reader, on pages that support it.
private struct ReaderSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let configuration = SFSafariViewController.Configuration()
        configuration.entersReaderIfAvailable = true
        return SFSafariViewController(url: url, configuration: configuration)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
