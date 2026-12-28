import Foundation
import Observation

/// Holdings and custom sources, shared by every board.
@MainActor
@Observable
final class LibraryStore {
    var positions: [Position] { didSet { store.save(positions, as: "positions") } }
    var customSources: [FeedSource] { didSet { store.save(customSources, as: "sources") } }

    private let store: DiskStore

    init(store: DiskStore = .shared) {
        self.store = store
        positions = store.load("positions") ?? []
        customSources = store.load("sources") ?? []
    }

    var sources: [FeedSource] { SourceCatalog.builtIn + customSources }
    func source(_ id: String) -> FeedSource? { sources.first { $0.id == id } }
}
