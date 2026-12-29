import Foundation

enum BoardTemplates {
    #if STORE_EDITION
    static func favorites() -> Board {
        Board(name: "Favorites", code: "FAV", symbol: "star", kind: .standing, modules: [
            Module(title: "My feeds", kind: .feed, priority: .primary, span: .tall, config: ModuleConfig(sourceIDs: [SourceCatalog.allCustom])),
            Module(title: "Agency news", kind: .feed, priority: .primary, span: .tall,
                   config: ModuleConfig(sourceIDs: ["nasa-news", "noaa-news", "dod-news", "eia-today"])),
            Module(title: "Rates and currencies", kind: .watchlist, priority: .secondary, span: .wide,
                   config: ModuleConfig(symbols: ["^TNX", "EURUSD=X", "USDJPY=X", "GBPUSD=X"])),
            Module(title: "Clocks", kind: .clocks, priority: .background, span: .small,
                   config: ModuleConfig(timeZoneIDs: ["America/New_York", "Europe/London", "Asia/Tokyo"])),
            Module(title: "Notes", kind: .notes, priority: .background, span: .small),
        ], refreshMinutes: 10)
    }

    static func markets() -> Board {
        Board(name: "Markets", code: "MKT", symbol: "chart.line.uptrend.xyaxis", kind: .standing, modules: [
            Module(title: "10-year Treasury yield", kind: .chart, priority: .primary, span: .wide, config: ModuleConfig(symbols: ["^TNX"], range: .year)),
            Module(title: "Calendar", kind: .calendar, priority: .primary, span: .wide),
            Module(title: "Rates and currencies", kind: .world, priority: .secondary, span: .tall),
            Module(title: "Economic news", kind: .feed, priority: .secondary, span: .tall,
                   config: ModuleConfig(sourceIDs: ["fed-press", "bea-news", "eia-today", "cftc-press", SourceCatalog.allCustom])),
            Module(title: "Exchanges", kind: .clocks, priority: .background, span: .small,
                   config: ModuleConfig(timeZoneIDs: ["America/New_York", "Europe/London", "Asia/Hong_Kong"])),
        ], trackedTerms: ["Fed", "inflation", "tariff"], refreshMinutes: 10)
    }
    #endif

    /// First-launch boards. New UUIDs are created on every call.
    static func starters() -> [Board] { [favorites(), markets(), hazards(), evolving(name: "Strait of Hormuz", query: "Strait of Hormuz")] }

    #if !STORE_EDITION
    static func favorites() -> Board {
        Board(name: "Favorites", code: "FAV", symbol: "star", kind: .standing, modules: [
            Module(title: "Portfolio", kind: .portfolio, priority: .primary, span: .wide),
            Module(title: "Top stories", kind: .feed, priority: .primary, span: .tall,
                   config: ModuleConfig(sourceIDs: ["bbc-world", "nyt-world", "npr-news", "guardian-world"])),
            Module(title: "Watchlist", kind: .watchlist, priority: .secondary, span: .wide,
                   config: ModuleConfig(symbols: ["^GSPC", "^IXIC", "NVDA", "AAPL", "BTC-USD"])),
            Module(title: "Technology", kind: .feed, priority: .secondary, span: .wide,
                   config: ModuleConfig(sourceIDs: ["ars", "verge", "hn"])),
            Module(title: "Clocks", kind: .clocks, priority: .background, span: .small,
                   config: ModuleConfig(timeZoneIDs: ["America/New_York", "Europe/London", "Asia/Tokyo"])),
            Module(title: "Notes", kind: .notes, priority: .background, span: .small),
        ])
    }

    static func markets() -> Board {
        Board(name: "Markets", code: "MKT", symbol: "chart.line.uptrend.xyaxis", kind: .standing, modules: [
            Module(title: "S&P 500", kind: .chart, priority: .primary, span: .wide, config: ModuleConfig(symbols: ["^GSPC"])),
            Module(title: "World markets", kind: .world, priority: .secondary, span: .tall),
            Module(title: "Calendar", kind: .calendar, priority: .secondary, span: .wide),
            Module(title: "Watchlist", kind: .watchlist, priority: .primary, span: .tall,
                   config: ModuleConfig(symbols: ["^GSPC", "^IXIC", "^VIX", "^TNX", "CL=F", "GC=F", "NVDA", "MSFT", "BTC-USD"])),
            Module(title: "Market news", kind: .feed, priority: .secondary, span: .tall,
                   config: ModuleConfig(sourceIDs: ["cnbc-top", "nyt-business", "marketwatch"])),
            Module(title: "Exchanges", kind: .clocks, priority: .background, span: .small,
                   config: ModuleConfig(timeZoneIDs: ["America/New_York", "Europe/London", "Asia/Hong_Kong"])),
            Module(title: "Portfolio", kind: .portfolio, priority: .secondary, span: .small),
        ], trackedTerms: ["Fed", "inflation", "earnings", "tariff"], refreshMinutes: 2)
    }
    #endif

    static func hazards() -> Board {
        Board(name: "Natural hazards", code: "NAT", symbol: "globe.americas", kind: .standing, modules: [
            Module(title: "Active hazards", kind: .hazards, priority: .primary, span: .tall),
            Module(title: "Storm coverage", kind: .situation, priority: .secondary, span: .wide,
                   config: ModuleConfig(query: "earthquake OR hurricane OR wildfire")),
        ], trackedTerms: ["earthquake", "hurricane", "wildfire", "flood"], refreshMinutes: 10)
    }

    /// A board that follows one developing situation.
    static func evolving(name: String, query: String) -> Board {
        let code = String(name.uppercased().filter(\.isLetter).prefix(3))
        var board = Board(name: name, code: code.isEmpty ? "SIT" : code, symbol: "scope", kind: .evolving, modules: [
            Module(title: "Situation", kind: .situation, priority: .primary, span: .tall, config: ModuleConfig(query: query)),
            Module(title: "Coverage volume", kind: .volume, priority: .secondary, span: .wide, config: ModuleConfig(query: query)),
            Module(title: "Media", kind: .media, priority: .secondary, span: .wide,
                   config: ModuleConfig(sourceIDs: ["yt-aljazeera", "yt-bbc", "yt-dw"], query: query)),
            Module(title: "Notes", kind: .notes, priority: .background, span: .wide),
        ], trackedTerms: [query], refreshMinutes: 3)
        if Edition.isStore {
            // Without built-in video channels, and with one GDELT request per board instead of two.
            board.modules.removeAll { $0.kind == .media || $0.kind == .volume }
            board.refreshMinutes = 10
        }
        if let region = TrafficRegion.matching(name + " " + query) { board.modules.insert(traffic(region), at: 1) }
        return board
    }

    static func traffic(_ region: TrafficRegion) -> Module {
        Module(title: "Ships and planes", kind: .traffic, priority: .primary, span: .tall, config: ModuleConfig(query: region.id))
    }

    /// A board split from one story on another board.
    static func following(name: String, query: StoryQuery, note: String) -> Board {
        var board = evolving(name: name, query: query.search)
        board.trackedTerms = [query.subject]
        for index in board.modules.indices {
            switch board.modules[index].kind {
            case .volume, .media: board.modules[index].config.query = query.subject
            case .notes: board.modules[index].config.note = note
            default: break
            }
        }
        return board
    }
}
