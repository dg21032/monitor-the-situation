import SwiftUI

@main
struct MonitorTheSituationApp: App {
    @State private var library: LibraryStore
    @State private var boards: BoardStore
    @State private var feed: FeedStore
    @State private var visits: VisitStore
    @State private var desk: DeskStore
    @AppStorage("appearance") private var appearance = "dark"

    init() {
        let library = LibraryStore()
        let feed = FeedStore(feeds: FeedClient(), market: MarketClient(), hazards: HazardClient(),
                             coverage: VolumeClient(), analyzer: RulesAnalyzer(), writer: ModelWriter(),
                             library: library)
        _library = State(initialValue: library)
        _boards = State(initialValue: BoardStore())
        _feed = State(initialValue: feed)
        _visits = State(initialValue: VisitStore())
        _desk = State(initialValue: DeskStore(company: CompanyClient(), searcher: SymbolSearchClient(), calendar: CalendarClient()))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(boards)
                .environment(feed)
                .environment(visits)
                .environment(desk)
                .preferredColorScheme(colorScheme)
                .tint(Theme.ink)
        }
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "system": return nil
        default: return .dark
        }
    }
}
