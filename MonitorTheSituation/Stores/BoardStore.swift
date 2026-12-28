import Foundation
import Observation

/// Owns the boards, which one is showing, and focus state. Saves on every change.
@MainActor
@Observable
final class BoardStore {
    private(set) var boards: [Board]
    var selectedID: UUID? { didSet { saveSelection() } }
    /// Focus holds you on the selected board: no paging, no strip, no activity from other boards.
    var isFocused = false
    /// The second board shown beside the first on a wide display.
    var pairedID: UUID?

    private let store: DiskStore
    private static let selectionKey = "selectedBoardID"

    init(store: DiskStore = .shared) {
        self.store = store
        let loaded = Self.addingTraffic(to: store.load("boards") ?? BoardTemplates.starters())
        boards = loaded
        let saved = UserDefaults.standard.string(forKey: Self.selectionKey).flatMap(UUID.init(uuidString:))
        selectedID = loaded.contains { $0.id == saved } ? saved : loaded.first?.id
        store.save(loaded, as: "boards")
    }

    /// Boards made before the traffic module get one, once, if they follow a strait or canal.
    private static func addingTraffic(to boards: [Board]) -> [Board] {
        let key = "addedTrafficModules"
        guard !UserDefaults.standard.bool(forKey: key) else { return boards }
        UserDefaults.standard.set(true, forKey: key)
        return boards.map { board in
            guard board.kind == .evolving, !board.modules.contains(where: { $0.kind == .traffic }),
                  let region = TrafficRegion.matching(board.name + " " + board.trackedTerms.joined(separator: " ")) else { return board }
            var updated = board
            updated.modules.insert(BoardTemplates.traffic(region), at: min(1, updated.modules.count))
            return updated
        }
    }

    var selected: Board? { board(selectedID) }
    var paired: Board? { pairedID == selectedID ? nil : board(pairedID) }

    func board(_ id: UUID?) -> Board? { boards.first { $0.id == id } }

    func select(_ id: UUID) {
        guard boards.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }

    func selectNext() { step(1) }
    func selectPrevious() { step(-1) }

    private func step(_ delta: Int) {
        guard !isFocused, let index = boards.firstIndex(where: { $0.id == selectedID }) else { return }
        let next = index + delta
        if boards.indices.contains(next) { selectedID = boards[next].id }
    }

    func add(_ board: Board) {
        boards.append(board)
        selectedID = board.id
        persist()
    }

    func update(_ board: Board) {
        guard let index = boards.firstIndex(where: { $0.id == board.id }) else { return }
        boards[index] = board
        persist()
    }

    func updateModule(_ module: Module, on boardID: UUID) {
        guard var board = board(boardID), let index = board.modules.firstIndex(where: { $0.id == module.id }) else { return }
        board.modules[index] = module
        update(board)
    }

    func delete(_ id: UUID) {
        guard boards.count > 1 else { return }
        boards.removeAll { $0.id == id }
        if selectedID == id { selectedID = boards.first?.id }
        if pairedID == id { pairedID = nil }
        isFocused = false
        persist()
    }

    func move(from offsets: IndexSet, to destination: Int) {
        let moving = offsets.map { boards[$0] }
        let insertAt = destination - offsets.filter { $0 < destination }.count
        for index in offsets.sorted(by: >) { boards.remove(at: index) }
        boards.insert(contentsOf: moving, at: insertAt)
        persist()
    }

    private func persist() { store.save(boards, as: "boards") }
    private func saveSelection() { UserDefaults.standard.set(selectedID?.uuidString, forKey: Self.selectionKey) }
}
