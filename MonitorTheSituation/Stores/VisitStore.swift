import Foundation
import Observation

/// Where a board stood when the user last left it.
struct VisitMark: Codable, Hashable, Sendable {
    var boardID: UUID
    var leftAt: Date
    var prices: [String: Double]
}

/// Remembers when each board was left and which catch-up cards are showing.
@MainActor
@Observable
final class VisitStore {
    /// Cards showing.
    private(set) var anchors: [UUID: VisitMark] = [:]
    private var marks: [UUID: VisitMark] = [:]
    /// Boards being looked at right now.
    private var visiting: Set<UUID> = []

    private let store: DiskStore
    private static let fileName = "visits"
    private static let minimumAway: TimeInterval = 30 * 60

    init(store: DiskStore = .shared) {
        self.store = store
        let saved: [VisitMark] = store.load(Self.fileName) ?? []
        marks = Dictionary(saved.map { ($0.boardID, $0) }, uniquingKeysWith: { _, last in last })
    }

    func isVisiting(_ boardID: UUID) -> Bool { visiting.contains(boardID) }

    func arrive(_ boardID: UUID, now: Date = .now) {
        guard visiting.insert(boardID).inserted else { return }
        if let mark = marks[boardID], now.timeIntervalSince(mark.leftAt) >= Self.minimumAway {
            anchors[boardID] = mark
        }
        // After a shorter absence a card that is still showing stays, until it is dismissed.
    }

    func leave(_ boardID: UUID, prices: [String: Double], now: Date = .now) {
        marks[boardID] = VisitMark(boardID: boardID, leftAt: now, prices: prices)
        visiting.remove(boardID)
        save()
    }

    func dismiss(_ boardID: UUID) {
        anchors[boardID] = nil
    }

    #if DEBUG
    /// Pretends the board was left `minutes` ago and arrives again.
    func backdate(_ boardID: UUID, minutes: Int, now: Date = .now) {
        var mark = marks[boardID] ?? VisitMark(boardID: boardID, leftAt: now, prices: [:])
        mark.leftAt = now.addingTimeInterval(-Double(minutes) * 60)
        marks[boardID] = mark
        save()
        visiting.remove(boardID)
        arrive(boardID, now: now)
    }
    #endif

    private func save() {
        store.save(Array(marks.values), as: Self.fileName)
    }
}
