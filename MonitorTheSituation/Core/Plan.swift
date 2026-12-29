import Foundation

/// What Awareness Pro adds. Following topics, the Brief, the maps, article pages and notes are free.
enum ProFeature: String, CaseIterable, Identifiable, Sendable {
    case boards, alerts, widgets, research, themes
    var id: String { rawValue }

    var title: String {
        switch self {
        case .boards: "As many boards as you want"
        case .alerts: "As many alerts as you want"
        case .widgets: "Medium and large widgets"
        case .research: "Company statements and Compare"
        case .themes: "Every theme"
        }
    }

    var detail: String {
        switch self {
        case .boards: "The free plan has \(Plan.freeBoards)"
        case .alerts: "The free plan has \(Plan.freeAlerts) on at a time"
        case .widgets: "Stories and prices on your Home Screen"
        case .research: "Income, balance sheet and cash flow, and up to five symbols on one chart"
        case .themes: "All palettes, any accent color and more number styles"
        }
    }

    var symbol: String {
        switch self {
        case .boards: "square.grid.2x2"
        case .alerts: "bell"
        case .widgets: "widget.medium"
        case .research: "building.columns"
        case .themes: "paintpalette"
        }
    }
}

/// The limits of the free plan. They apply to adding more. Nothing made earlier is taken away when Pro ends.
struct Plan: Equatable, Sendable {
    static let freeBoards = 5
    static let freeAlerts = 3
    static let freePalettes: Set<ThemePalette> = [.matte, .graphite]
    static let freeFigures: Set<ThemeFigures> = [.mono]

    var isPro: Bool

    func canAddBoard(having count: Int) -> Bool { isPro || count < Self.freeBoards }
    func canTurnOnAlert(having active: Int) -> Bool { isPro || active < Self.freeAlerts }
    func allows(_ palette: ThemePalette) -> Bool { isPro || Self.freePalettes.contains(palette) }
    func allows(_ figures: ThemeFigures) -> Bool { isPro || Self.freeFigures.contains(figures) }
}
