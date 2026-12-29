import Foundation

/// The fixed list behind the world markets screen.
enum WorldMarkets {
    struct Entry: Identifiable, Hashable, Sendable {
        var symbol: String
        var name: String
        var id: String { symbol }
    }
    struct Group: Identifiable, Hashable, Sendable {
        var name: String
        var entries: [Entry]
        /// Yields are shown in percent and their change in basis points.
        var isYield = false
        var id: String { name }
    }

    #if STORE_EDITION
    /// Daily figures from the US Treasury and the European Central Bank.
    static let groups: [Group] = [
        Group(name: "US rates", entries: [
            Entry(symbol: "^IRX", name: "3-month"), Entry(symbol: "UST2Y", name: "2-year"), Entry(symbol: "^FVX", name: "5-year"),
            Entry(symbol: "^TNX", name: "10-year"), Entry(symbol: "^TYX", name: "30-year"),
        ], isYield: true),
        Group(name: "Dollar", entries: [
            Entry(symbol: "EURUSD=X", name: "EUR/USD"), Entry(symbol: "GBPUSD=X", name: "GBP/USD"), Entry(symbol: "USDJPY=X", name: "USD/JPY"),
            Entry(symbol: "USDCNY=X", name: "USD/CNY"), Entry(symbol: "USDCAD=X", name: "USD/CAD"), Entry(symbol: "USDMXN=X", name: "USD/MXN"),
            Entry(symbol: "USDINR=X", name: "USD/INR"), Entry(symbol: "AUDUSD=X", name: "AUD/USD"),
        ]),
        Group(name: "Euro", entries: [
            Entry(symbol: "EURGBP=X", name: "EUR/GBP"), Entry(symbol: "EURCHF=X", name: "EUR/CHF"), Entry(symbol: "EURJPY=X", name: "EUR/JPY"),
        ]),
    ]
    #else
    static let groups: [Group] = [
        Group(name: "Americas", entries: [
            Entry(symbol: "^GSPC", name: "S&P 500"), Entry(symbol: "^IXIC", name: "Nasdaq"), Entry(symbol: "^DJI", name: "Dow"),
            Entry(symbol: "^RUT", name: "Russell 2000"), Entry(symbol: "^GSPTSE", name: "Toronto"), Entry(symbol: "^BVSP", name: "Sao Paulo"),
        ]),
        Group(name: "Europe", entries: [
            Entry(symbol: "^FTSE", name: "FTSE 100"), Entry(symbol: "^GDAXI", name: "DAX"), Entry(symbol: "^FCHI", name: "CAC 40"),
            Entry(symbol: "^STOXX50E", name: "Euro Stoxx 50"),
        ]),
        Group(name: "Asia Pacific", entries: [
            Entry(symbol: "^N225", name: "Nikkei 225"), Entry(symbol: "^HSI", name: "Hang Seng"), Entry(symbol: "000001.SS", name: "Shanghai"),
            Entry(symbol: "^KS11", name: "KOSPI"), Entry(symbol: "^NSEI", name: "Nifty 50"), Entry(symbol: "^AXJO", name: "ASX 200"),
        ]),
        Group(name: "US rates", entries: [
            Entry(symbol: "^IRX", name: "3-month bill"), Entry(symbol: "^FVX", name: "5-year"), Entry(symbol: "^TNX", name: "10-year"),
            Entry(symbol: "^TYX", name: "30-year"),
        ], isYield: true),
        Group(name: "Currencies", entries: [
            Entry(symbol: "DX-Y.NYB", name: "Dollar index"), Entry(symbol: "EURUSD=X", name: "EUR/USD"), Entry(symbol: "GBPUSD=X", name: "GBP/USD"),
            Entry(symbol: "USDJPY=X", name: "USD/JPY"), Entry(symbol: "USDCNY=X", name: "USD/CNY"),
        ]),
        Group(name: "Commodities", entries: [
            Entry(symbol: "CL=F", name: "WTI crude"), Entry(symbol: "BZ=F", name: "Brent crude"), Entry(symbol: "NG=F", name: "Natural gas"),
            Entry(symbol: "GC=F", name: "Gold"), Entry(symbol: "SI=F", name: "Silver"), Entry(symbol: "HG=F", name: "Copper"),
        ]),
        Group(name: "Volatility and crypto", entries: [
            Entry(symbol: "^VIX", name: "VIX"), Entry(symbol: "BTC-USD", name: "Bitcoin"), Entry(symbol: "ETH-USD", name: "Ether"),
        ]),
    ]
    #endif

    static func isYield(_ symbol: String) -> Bool {
        groups.contains { (group: Group) -> Bool in group.isYield && group.entries.contains { $0.symbol == symbol } }
    }

    /// "+1.25%", or basis points for a yield, where a percent of a percent would mislead.
    static func changeText(_ quote: Quote) -> String { WorldFormat.change(quote, isYield: isYield(quote.symbol)) }

    static func name(_ symbol: String) -> String? {
        groups.lazy.flatMap(\.entries).first { $0.symbol == symbol }?.name
    }

    static let symbols: [String] = groups.flatMap { group in group.entries.map(\.symbol) }
}
