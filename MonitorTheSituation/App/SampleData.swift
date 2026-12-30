#if DEBUG
import Foundation

/// Invented headlines, outlets, ships and prices for App Store pictures: launch with `-sample YES`.
/// Nothing here goes to the network, and saved boards are left alone.
enum SampleData {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "sample") }

    static func prepare(_ disk: DiskStore) {
        disk.save([Position(symbol: "NVDA", quantity: 40, costBasis: 118), Position(symbol: "AAPL", quantity: 25, costBasis: 201),
                   Position(symbol: "BTC-USD", quantity: 0.4, costBasis: 61_000)], as: "positions")
    }

    fileprivate static let outlets = ["Harbor Post", "Meridian Wire", "The Daily Ledger", "Northlight News", "Gulf Shipping Review", "Continental"]

    fileprivate static func item(_ id: String, _ title: String, _ summary: String, outlet: Int, minutes: Double) -> SignalItem {
        SignalItem(id: "sample-\(id)-\(outlet)", kind: .article, title: title, summary: summary,
                   url: URL(string: "https://example.com/\(id)/\(outlet)"), sourceID: "sample-\(outlet)", sourceName: outlets[outlet],
                   publishedAt: Date.now.addingTimeInterval(-minutes * 60))
    }

    fileprivate static let strait: [SignalItem] = [
        item("convoy", "Escorted convoy of nine tankers clears Strait of Hormuz", "Nine tankers crossed overnight with naval escort, the largest group this month.", outlet: 0, minutes: 12),
        item("convoy", "Nine tankers clear Strait of Hormuz under escort", "The convoy moved out before dawn, ship operators said.", outlet: 1, minutes: 25),
        item("convoy", "Tanker convoy clears the Strait of Hormuz with naval escort", "", outlet: 4, minutes: 31),
        item("convoy", "Largest tanker convoy in weeks clears Strait of Hormuz", "", outlet: 2, minutes: 48),
        item("insurance", "Insurers cut war risk premium for Hormuz crossings", "Two underwriters lowered quotes after a quiet week.", outlet: 4, minutes: 55),
        item("insurance", "War risk premium for Hormuz crossings falls as insurers cut quotes", "", outlet: 2, minutes: 80),
        item("talks", "Gulf states agree to meet on shared shipping lanes", "Ministers will discuss a common traffic scheme on Thursday.", outlet: 1, minutes: 95),
        item("talks", "Ministers from Gulf states to meet on shipping lanes Thursday", "", outlet: 3, minutes: 130),
        item("port", "Fujairah terminal adds berths as ships wait outside the strait", "", outlet: 4, minutes: 170),
    ]

    fileprivate static let markets: [SignalItem] = [
        item("rates", "Central bank holds rates and signals patience", "Officials want more evidence that inflation is easing.", outlet: 2, minutes: 18),
        item("rates", "Rates held steady as central bank signals patience on inflation", "", outlet: 1, minutes: 33),
        item("chips", "Chip makers lift forecasts on data center orders", "Three suppliers raised guidance for the quarter.", outlet: 3, minutes: 62),
        item("chips", "Data center orders lift chip makers' forecasts", "", outlet: 5, minutes: 75),
        item("oil", "Oil slips as tanker traffic picks up", "", outlet: 4, minutes: 88),
    ]

    fileprivate static let world: [SignalItem] = [
        item("rail", "Six countries sign plan for overnight rail network", "The first new routes could open in two years.", outlet: 5, minutes: 21),
        item("rail", "Overnight rail network plan signed by six countries", "", outlet: 0, minutes: 40),
        item("moon", "Lunar lander sends back first pictures from south pole", "", outlet: 3, minutes: 66),
        item("reef", "Coral reef shows strongest recovery in a decade", "Divers counted new growth at 40 of 52 sites.", outlet: 0, minutes: 120),
    ]

    fileprivate static let hazards: [SignalItem] = [
        item("fire", "Crews contain coastal wildfire after three days", "Residents began returning home on Monday.", outlet: 3, minutes: 35),
        item("fire", "Coastal wildfire contained as residents return", "", outlet: 5, minutes: 52),
        item("storm", "Hurricane season ends quieter than forecast", "", outlet: 2, minutes: 140),
    ]

    static func name(_ symbol: String) -> String {
        let companies = ["NVDA": "NVIDIA", "AAPL": "Apple", "MSFT": "Microsoft"]
        return companies[symbol] ?? WorldMarkets.name(symbol) ?? symbol
    }

    static let prices: [String: Double] = [
        "^GSPC": 7412, "^IXIC": 25_080, "^DJI": 51_300, "^RUT": 2790, "^GSPTSE": 31_900, "^BVSP": 158_000, "^FTSE": 9870, "^GDAXI": 24_600,
        "^FCHI": 8210, "^STOXX50E": 5760, "^N225": 50_900, "^HSI": 26_100, "000001.SS": 3920, "^KS11": 4120, "^NSEI": 26_300, "^AXJO": 8790,
        "^IRX": 3.52, "^FVX": 3.71, "^TNX": 4.12, "^TYX": 4.78, "DX-Y.NYB": 98.4, "EURUSD=X": 1.1742, "GBPUSD=X": 1.3388, "USDJPY=X": 154.2,
        "USDCNY=X": 7.04, "CL=F": 71.3, "BZ=F": 74.9, "NG=F": 4.02, "GC=F": 4310, "SI=F": 62.4, "HG=F": 5.31, "^VIX": 15.2, "BTC-USD": 96_400,
        "UST2Y": 3.58, "USDCAD=X": 1.3712, "USDMXN=X": 18.04, "USDINR=X": 88.7, "AUDUSD=X": 0.6622, "EURGBP=X": 0.8771, "EURCHF=X": 0.9312, "EURJPY=X": 181.1,
        "ETH-USD": 3380, "NVDA": 188.4, "AAPL": 274.1, "MSFT": 486.9,
    ]
}

struct SampleFeeds: FeedProviding {
    func items(from source: FeedSource) async throws -> [SignalItem] {
        switch source.category {
        case .markets: return SampleData.markets
        case .video: return []
        default: return SampleData.world
        }
    }

    func search(_ query: String) async throws -> [SignalItem] {
        query.lowercased().contains("hormuz") ? SampleData.strait : SampleData.hazards
    }
}

struct SampleMarket: QuoteProviding {
    func quote(symbol: String, range: ChartRange) async throws -> Quote {
        let price = SampleData.prices[symbol] ?? 100
        // The same symbol always draws the same line.
        var seed = symbol.unicodeScalars.reduce(UInt64(17)) { (sum: UInt64, scalar: Unicode.Scalar) -> UInt64 in (sum &* 31) &+ UInt64(scalar.value) }
        var values: [Double] = []
        var level = 1.0
        for _ in 0..<78 {
            seed = (seed &* 6_364_136_223_846_793_005) &+ 1_442_695_040_888_963_407
            level += (Double(seed >> 40) / Double(1 << 24) - 0.485) * 0.004
            values.append(level)
        }
        let last = values.last ?? 1
        let start = Date.now.addingTimeInterval(-78 * 300)
        let points = values.enumerated().map { (index: Int, value: Double) -> PricePoint in
            PricePoint(date: start.addingTimeInterval(Double(index) * 300), value: value / last * price)
        }
        return Quote(symbol: symbol, name: SampleData.name(symbol), price: price, previousClose: price / last, points: points, asOf: .now)
    }
}

struct SampleHazards: HazardProviding {
    func hazards() async throws -> [SignalItem] {
        let places: [(String, Double, Double, Double)] = [
            ("Banda Sea", -6.4, 129.7, 6.1), ("Near the east coast of Honshu", 37.9, 142.6, 5.4), ("Mindanao, Philippines", 6.9, 126.4, 5.2), ("Hindu Kush, Afghanistan", 36.4, 70.7, 4.9),
            ("Southwest of Sumatra", -4.8, 102.1, 5.6), ("Taiwan region", 24.1, 121.9, 4.8), ("Tibetan Plateau", 33.2, 87.5, 4.7),
        ]
        return places.enumerated().map { (index: Int, place: (String, Double, Double, Double)) -> SignalItem in
            SignalItem(id: "sample-quake-\(index)", kind: .hazard, title: "M \(place.3) - \(place.0)", sourceID: "usgs", sourceName: "Sample",
                       publishedAt: Date.now.addingTimeInterval(-Double(index + 1) * 5200), latitude: place.1, longitude: place.2, magnitude: place.3)
        }
    }
}

struct SampleVolume: VolumeProviding {
    func volume(for query: String) async throws -> [VolumePoint] {
        (0..<168).map { (hour: Int) -> VolumePoint in
            let wave = sin(Double(hour) / 9) * 0.25 + sin(Double(hour) / 31) * 0.4
            let rise = hour > 140 ? Double(hour - 140) * 0.05 : 0
            return VolumePoint(date: Date.now.addingTimeInterval(Double(hour - 168) * 3600), value: 1.4 + wave + rise)
        }
    }
}

struct SampleCalendar: CalendarProviding {
    func events(from start: Date, to end: Date) async throws -> [EconomicEvent] {
        let list: [(String, String, Double, EconomicEvent.Importance)] = [
            ("Consumer Price Index", "BLS", 20, .high), ("Retail sales", "BEA", 44, .medium), ("Fed meeting decision", "Federal Reserve", 70, .high),
            ("Employment situation", "BLS", 118, .high), ("Gross domestic product", "BEA", 190, .high),
        ]
        return list.map { (row: (String, String, Double, EconomicEvent.Importance)) -> EconomicEvent in
            EconomicEvent(id: "sample-" + row.0, title: row.0, source: row.1, date: Date.now.addingTimeInterval(row.2 * 3600), hasTime: true, importance: row.3, url: nil)
        }
    }
}

struct SampleTraffic: AircraftProviding, VesselProviding, TransitProviding {
    func aircraft(in region: TrafficRegion) async throws -> [Aircraft] {
        let spots: [(Double, Double, Double)] = [(25.3, 55.4, 310), (25.6, 56.0, 120), (26.9, 56.9, 75), (25.1, 56.3, 200), (26.1, 57.4, 285), (27.2, 55.2, 140), (25.9, 55.1, 40)]
        return spots.enumerated().map { (index: Int, spot: (Double, Double, Double)) -> Aircraft in
            Aircraft(id: "sample\(index)", callsign: "SMPL\(210 + index * 17)", type: "A320", latitude: spot.0, longitude: spot.1, altitudeFeet: 28_000 + Double(index) * 1500,
                     isOnGround: false, speedKnots: 440, track: spot.2, seenAt: .now, hasPoorGPS: false)
        }
    }

    func vessels(in region: TrafficRegion) async throws -> VesselReport {
        let rows: [(String, VesselKind, Double, Double, Double, Double)] = [
            ("NORTHERN CREST", .tanker, 26.52, 56.52, 118, 333), ("AMBER TIDE", .tanker, 26.40, 56.68, 150, 274), ("SILVER MERIDIAN", .tanker, 26.18, 56.76, 170, 330),
            ("OCEAN LANTERN", .tanker, 25.86, 56.78, 165, 249), ("BLUE HERALD", .tanker, 26.44, 56.18, 255, 333), ("CORAL VENTURE", .tanker, 26.30, 55.86, 250, 183),
            ("PACIFIC HARROW", .cargo, 25.52, 56.92, 340, 366), ("EASTERN WILLOW", .cargo, 25.28, 57.24, 320, 299), ("TERN ISLAND", .cargo, 26.14, 55.52, 70, 190),
            ("MERCHANT ROWAN", .cargo, 26.58, 56.34, 95, 225), ("GULF PETREL", .service, 25.72, 56.52, 0, 48), ("HARBOR FINCH", .service, 25.40, 56.44, 0, 36),
            ("SEA CARAWAY", .cargo, 25.20, 56.50, 0, 200), ("DUNE STAR", .tanker, 25.24, 56.62, 0, 250), ("KESTREL BAY", .passenger, 25.62, 55.48, 210, 140),
        ]
        let ships = rows.enumerated().map { (index: Int, row: (String, VesselKind, Double, Double, Double, Double)) -> Vessel in
            let isStopped = row.4 == 0
            return Vessel(id: "99900000\(index)", name: row.0, kind: row.1, latitude: row.2, longitude: row.3, speedKnots: isStopped ? 0 : 12.4, course: row.4,
                          destination: isStopped ? "" : "FUJAIRAH", lengthMeters: row.5, draughtMeters: 11.8, flag: "Panama",
                          status: isStopped ? "At anchor" : "Under way", seenAt: Date.now.addingTimeInterval(-Double(index) * 20))
        }
        return VesselReport(vessels: ships, credits: [])
    }

    func transits(passage: String) async throws -> [DailyTransits] {
        // The open tracker has 30 days, through yesterday.
        if Edition.isStore {
            return (0..<30).map { (day: Int) -> DailyTransits in
                let total = 17 + day / 5 + (day * 7919 + 131) % 7
                return DailyTransits(date: Date.now.addingTimeInterval(Double(day - 30) * 86_400), total: total, tankers: total / 2)
            }
        }
        return (0..<420).map { (day: Int) -> DailyTransits in
            let noise = Double((day * 7919 + 131) % 23) - 11
            let usual = 92 + sin(Double(day) / 40) * 6 + noise
            let level = day < 300 ? usual : min(usual, 22 + Double(day - 300) * 0.42 + noise * 0.4)
            return DailyTransits(date: Date.now.addingTimeInterval(Double(day - 425) * 86_400), total: Int(level), tankers: Int(level * 0.55))
        }
    }
}

struct SampleArticles: ArticleProviding, ArticleSummarizing {
    func article(at url: URL) async throws -> ArticleText { ArticleText(access: .full, body: "Sample") }

    func summary(title: String, body: String) async throws -> ArticleSummary? {
        ArticleSummary(gist: "Nine tankers crossed the strait overnight in one escorted group, the largest this month.",
                       points: ["Two naval vessels led the group and a third followed.", "Ship operators say more companies have asked to join the next crossing.",
                                "Crossings are still well below their usual level."])
    }
}
#endif
