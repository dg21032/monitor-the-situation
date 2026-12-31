import BackgroundTasks
import SwiftUI
import UserNotifications

@main
struct MonitorTheSituationApp: App {
    @State private var library: LibraryStore
    @State private var boards: BoardStore
    @State private var feed: FeedStore
    @State private var visits: VisitStore
    @State private var desk: DeskStore
    @State private var alerts: AlertStore
    @State private var traffic: TrafficStore
    @State private var articles: ArticleStore
    @AppStorage("appearance") private var appearance = "dark"
    @Environment(\.scenePhase) private var scenePhase
    /// Held here because the notification center keeps only a weak reference.
    private let notifications = NotificationRouter()

    private let widgets: WidgetWriter

    init() {
        var feeds: any FeedProviding = FeedClient()
        #if STORE_EDITION
        var market: any QuoteProviding = OpenMarketClient()
        let searcher: any SymbolSearching = FinnhubClient()
        #else
        var market: any QuoteProviding = MarketClient()
        let searcher: any SymbolSearching = SymbolSearchClient()
        #endif
        var hazards: any HazardProviding = HazardClient()
        var coverage: any VolumeProviding = VolumeClient()
        var calendar: any CalendarProviding = CalendarClient()
        var articles = ArticleStore(client: ArticleClient(), summarizer: ArticleSummarizer())
        #if STORE_EDITION
        var liveTraffic = TrafficStore(aircraft: AircraftClient(), vessels: OpenVesselClient(), transits: OpenTransitClient())
        #else
        var liveTraffic = TrafficStore(aircraft: AircraftClient(), vessels: VesselClient(), transits: TransitClient())
        #endif
        #if DEBUG
        if SampleData.isOn {
            SampleData.prepare(.shared)
            feeds = SampleFeeds()
            market = SampleMarket()
            hazards = SampleHazards()
            coverage = SampleVolume()
            calendar = SampleCalendar()
            articles = ArticleStore(client: SampleArticles(), summarizer: SampleArticles())
            liveTraffic = TrafficStore(aircraft: SampleTraffic(), vessels: SampleTraffic(), transits: SampleTraffic())
        }
        #endif
        let traffic = liveTraffic
        let library = LibraryStore()
        let boards = BoardStore()
        let feed = FeedStore(feeds: feeds, market: market, hazards: hazards, coverage: coverage,
                             analyzer: RulesAnalyzer(), writer: ModelWriter(), library: library)
        let alerts = AlertStore()
        let widgets = WidgetWriter()
        // Wired here, not in a view: a background launch may never show one.
        feed.onRefresh = { [weak feed] (board: Board) in
            guard let feed else { return }
            alerts.refreshed(board: board, feed: feed)
            widgets.write(boards: boards.boards, feed: feed, traffic: traffic, sources: library.sources)
        }
        alerts.trafficFindings = { (id: String) -> [TrafficFinding] in await traffic.findingsNow(id) }
        alerts.boardHolding = { (symbol: String) -> UUID? in
            boards.boards.first { $0.symbols.contains(symbol) }?.id
        }
        self.widgets = widgets
        _library = State(initialValue: library)
        _boards = State(initialValue: boards)
        _feed = State(initialValue: feed)
        _visits = State(initialValue: VisitStore())
        _desk = State(initialValue: DeskStore(company: CompanyClient(), searcher: searcher, calendar: calendar))
        _alerts = State(initialValue: alerts)
        _articles = State(initialValue: articles)
        _traffic = State(initialValue: traffic)
        UNUserNotificationCenter.current().delegate = notifications
        ProStore.shared.start()
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "widgetCheck") { Task { await WidgetFetcher.checkStarters() } }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(boards)
                .environment(feed)
                .environment(visits)
                .environment(desk)
                .environment(alerts)
                .environment(traffic)
                .environment(articles)
                .preferredColorScheme(colorScheme)
                .tint(Theme.ink)
        }
        .onChange(of: ProStore.shared.isPro) { (_: Bool, _: Bool) in
            widgets.write(boards: boards.boards, feed: feed, traffic: traffic, sources: library.sources)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                BackgroundRefresh.schedule()
                // Reading a board, renaming it or changing the theme shows on the widgets too.
                widgets.write(boards: boards.boards, feed: feed, traffic: traffic, sources: library.sources)
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) { [boards, feed, alerts] in
            await BackgroundRefresh.run(boards: boards, feed: feed, alerts: alerts)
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

/// The periodic check while the app is closed. It never marks a board as visited or seen.
enum BackgroundRefresh {
    static let identifier = "com.dg21032.monitorthesituation.refresh"
    private static let boardLimit = 3

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date.now.addingTimeInterval(30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Returns after 20 seconds at the latest, even if some load ignores cancellation.
    @MainActor
    static func run(boards: BoardStore, feed: FeedStore, alerts: AlertStore) async {
        schedule()
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        let work = Task { @MainActor in
            await check(boards: boards, feed: feed, alerts: alerts)
            continuation.finish()
        }
        let limit = Task {
            try? await Task.sleep(for: .seconds(20))
            continuation.finish()
        }
        // Also ends when the system cancels this task.
        for await _ in stream {}
        work.cancel()
        limit.cancel()
    }

    @MainActor
    private static func check(boards: BoardStore, feed: FeedStore, alerts: AlertStore) async {
        feed.loadFromDisk(boards.boards)
        // Prices are quick, so they go first.
        await alerts.evaluate(board: nil, feed: feed)
        if Task.isCancelled { return }
        let wanted = alerts.boardsToCheck(boards.boards, selected: boards.selectedID)
        let due = wanted.filter { feed.isStale($0) }.prefix(boardLimit)
        await withTaskGroup(of: Void.self) { group in
            for board in due {
                group.addTask { await feed.refresh(board) }
            }
        }
        await alerts.drain()
    }
}

/// Opens the board of a tapped alert, and shows alerts that arrive while the app is open.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let text = response.notification.request.content.userInfo[SystemNotifications.boardKey] as? String
        if let id = text.flatMap({ UUID(uuidString: $0) }) {
            Task { @MainActor in AppRouter.shared.open(id) }
        }
        completionHandler()
    }
}
