import CoreGraphics
import Foundation
import Observation

/// A module opened on its own.
struct ModuleRef: Hashable {
    var boardID: UUID
    var moduleID: UUID
}

enum ShellSheet: Identifiable, Hashable {
    case overview, newBoard, settings, command, alerts, themes, intro
    case company(symbol: String)
    case article(SignalItem)
    case editBoard(UUID)
    case story(boardID: UUID, storyID: String)
    case followStory(boardID: UUID, storyID: String)
    case pro(ProFeature)

    var id: String {
        switch self {
        case .overview: "overview"
        case .newBoard: "newBoard"
        case .settings: "settings"
        case .command: "command"
        case .alerts: "alerts"
        case .themes: "themes"
        case .intro: "intro"
        case .company(let symbol): "company-\(symbol)"
        case .article(let item): "article-\(item.id)"
        case .editBoard(let id): "edit-\(id.uuidString)"
        case .story(let boardID, let storyID): "story-\(boardID.uuidString)-\(storyID)"
        case .followStory(let boardID, let storyID): "follow-\(boardID.uuidString)-\(storyID)"
        case .pro(let feature): "pro-\(feature.rawValue)"
        }
    }
}

/// Interface state that must survive folding and unfolding, so it lives above the size-class branch.
@MainActor
@Observable
final class ShellState {
    var sheet: ShellSheet?
    var detail: ModuleRef?
    /// Boards showing the Brief instead of tiles on a compact display.
    var briefBoards: Set<UUID> = []
    /// "Show beside: Nothing" on a wide display.
    var hidesSecondary = false
    /// Where each board's tiles were left, so folding returns to about the same place.
    @ObservationIgnored var scrollOffsets: [UUID: CGFloat] = [:]
}
