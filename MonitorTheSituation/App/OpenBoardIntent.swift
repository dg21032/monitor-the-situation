import AppIntents
import Foundation
import Observation

/// Carries a request to open a board from intents and links to the interface.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()
    var requestedBoardID: UUID?

    func open(_ id: UUID) { requestedBoardID = id }

    /// Handles mts://board/<uuid>.
    func handle(_ url: URL) {
        guard url.scheme == "mts", url.host() == "board", let id = UUID(uuidString: url.lastPathComponent) else { return }
        open(id)
    }
}

struct BoardEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Board"
    static let defaultQuery = BoardEntityQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct BoardEntityQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [BoardEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [BoardEntity] { all() }

    private func all() -> [BoardEntity] {
        let boards: [Board] = DiskStore.shared.load("boards") ?? []
        return boards.map { BoardEntity(id: $0.id, name: $0.name) }
    }
}

struct OpenBoardIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open board"

    @Parameter(title: "Board")
    var target: BoardEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.open(target.id)
        return .result()
    }
}

struct MonitorShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenBoardIntent(),
            phrases: [
                "Open \(\.$target) in \(.applicationName)",
                "Open a board in \(.applicationName)"
            ],
            shortTitle: "Open board",
            systemImageName: "square.grid.2x2"
        )
    }
}
