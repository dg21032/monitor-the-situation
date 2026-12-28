import SwiftUI

private func mediaItems(_ items: [SignalItem]) -> [SignalItem] {
    items.filter { $0.kind == .video || $0.imageURL != nil }
}

private func noMedia(_ module: Module) -> String {
    module.config.query.isEmpty ? "No videos from these outlets yet."
        : "No recent videos from these outlets mention \(module.config.query)."
}

private struct MediaCard: View {
    let item: SignalItem
    let titleLines: Int
    @Environment(\.openURL) private var openURL

    init(item: SignalItem, titleLines: Int) {
        self.item = item
        self.titleLines = titleLines
    }

    var body: some View {
        Button {
            if let url = item.url { openURL(url) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                thumbnail
                Text(item.title)
                    .font(.mtsBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(titleLines)
                    .multilineTextAlignment(.leading)
                    .layoutPriority(1)
                Text("\(item.sourceName)  \(Fmt.age(item.publishedAt))")
                    .font(.mtsCaption)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isLink)
    }

    private var spoken: String {
        let prefix = item.kind == .video ? "Video. " : ""
        return "\(prefix)\(item.title). \(item.sourceName), \(Fmt.age(item.publishedAt))"
    }

    private var thumbnail: some View {
        Theme.raised
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                AsyncImage(url: item.imageURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Theme.raised
                }
            }
            .clipped()
            .overlay {
                if item.kind == .video {
                    Image(systemName: "play.fill")
                        .font(.mtsTitle)
                        .foregroundStyle(Theme.ink)
                        .frame(width: 36, height: 36)
                        .background(Theme.surface)
                        .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
                }
            }
            .contentShape(Rectangle())
    }
}

struct MediaTile: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed
    @Environment(\.dynamicTypeSize) private var typeSize

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let items = mediaItems(feed.items(for: module, on: board))
        if !items.isEmpty {
            pager(Array(items.prefix(10)))
        } else if module.config.sourceIDs.isEmpty {
            TileMessage(text: "Add video outlets in the module settings.")
        } else {
            TileMessage(text: TileText.empty(isLoading: feed.refreshing.contains(board.id),
                                             error: feed.moduleErrors[module.id],
                                             fallback: noMedia(module)))
        }
    }

    private func pager(_ items: [SignalItem]) -> some View {
        GeometryReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(items) { item in
                        MediaCard(item: item, titleLines: typeSize.isAccessibilitySize ? 1 : 2)
                            .padding(8)
                            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
        }
    }
}

struct MediaDetail: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let items = mediaItems(feed.items(for: module, on: board))
        if items.isEmpty {
            TileMessage(text: module.config.sourceIDs.isEmpty
                        ? "Add video outlets in the module settings." : noMedia(module))
        } else {
            LazyVStack(alignment: .leading, spacing: Theme.gutter) {
                ForEach(items) { item in
                    MediaCard(item: item, titleLines: 3)
                    Hairline()
                }
            }
            .padding(Theme.gutter)
        }
    }
}
