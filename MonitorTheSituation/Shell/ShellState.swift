import Foundation
import Observation

/// A module opened on its own.
struct ModuleRef: Hashable {
    var boardID: UUID
    var moduleID: UUID
}

enum ShellSheet: Identifiable, Hashable {
    case overview, newBoard, settings
    case editBoard(UUID)
    case story(boardID: UUID, storyID: String)
    case followStory(boardID: UUID, storyID: String)

    var id: String {
        switch self {
        case .overview: "overview"
        case .newBoard: "newBoard"
        case .settings: "settings"
        case .editBoard(let id): "edit-\(id.uuidString)"
        case .story(let boardID, let storyID): "story-\(boardID.uuidString)-\(storyID)"
        case .followStory(let boardID, let storyID): "follow-\(boardID.uuidString)-\(storyID)"
        }
    }
}

/// Interface state that must survive folding and unfolding, so it lives above the size-class branch.
@MainActor
@Observable
final class ShellState {
    var sheet: ShellSheet?
    var detail: ModuleRef?
    /// Boards showing the Stream instead of tiles on a compact display.
    var streamBoards: Set<UUID> = []
    /// "Show beside: Nothing" on a wide display.
    var hidesSecondary = false
}
