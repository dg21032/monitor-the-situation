import SwiftUI
import MapKit

private func located(_ items: [SignalItem]) -> [SignalItem] {
    items.filter { $0.latitude != nil && $0.longitude != nil }
}

private struct HazardMap: View {
    let items: [SignalItem]
    let isInteractive: Bool

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: isInteractive ? .all : []) {
            ForEach(items) { item in
                if let latitude = item.latitude, let longitude = item.longitude {
                    Annotation(item.title,
                               coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)) {
                        HazardMarker(item: item)
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
    }
}

private struct HazardMarker: View {
    let item: SignalItem

    private var side: CGFloat {
        guard let magnitude = item.magnitude else { return 10 }
        return CGFloat(max(6.0, (magnitude - 2.0) * 5.0))
    }

    private var color: Color {
        (item.magnitude ?? 0) >= 6 ? Theme.down : Theme.caution
    }

    var body: some View {
        Rectangle()
            .fill(color.opacity(0.35))
            .overlay(Rectangle().strokeBorder(color, lineWidth: 1.5))
            .frame(width: side, height: side)
            .accessibilityLabel(item.title)
    }
}

struct HazardsTile: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let items = feed.items(for: module, on: board)
        if items.isEmpty {
            TileMessage(text: TileText.empty(isLoading: feed.refreshing.contains(board.id),
                                             error: feed.moduleErrors[module.id],
                                             fallback: TileText.waiting))
        } else {
            HazardMap(items: located(items), isInteractive: false)
                .allowsHitTesting(false)
                .accessibilityLabel("Hazard map, \(items.count) events")
        }
    }
}

struct HazardsDetail: View {
    private let module: Module
    private let board: Board
    @Environment(FeedStore.self) private var feed

    init(module: Module, board: Board) {
        self.module = module
        self.board = board
    }

    var body: some View {
        let items = feed.items(for: module, on: board)
        VStack(alignment: .leading, spacing: 0) {
            notify
            Hairline()
            events(items)
        }
    }

    private var notify: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            Text("Earthquakes of magnitude 6 or more")
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            NotifyButton(condition: .quake(magnitude: 6), about: "earthquakes of magnitude 6 or more")
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, Theme.gap)
    }

    @ViewBuilder private func events(_ items: [SignalItem]) -> some View {
        if items.isEmpty {
            TileMessage(text: TileText.waiting)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HazardMap(items: located(items), isInteractive: true)
                    .frame(height: 320)
                    .clipShape(Rectangle())
                Hairline()
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(items) { item in
                        TileHeadlineRow(item: item)
                        Hairline()
                    }
                }
            }
        }
    }
}
