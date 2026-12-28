import Foundation

/// Keeps stale boards fresh while the scene is active.
@MainActor
final class RefreshLoop {
    private var loop: Task<Void, Never>?
    private var extras: [UUID: Task<Void, Never>] = [:]

    func start(boards: BoardStore, feed: FeedStore) {
        guard loop == nil else { return }
        feed.loadFromDisk(boards.boards)
        loop = Task {
            while !Task.isCancelled {
                await pass(boards: boards, feed: feed)
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        for task in extras.values { task.cancel() }
        extras = [:]
    }

    /// Refreshes one board outside the regular pass, for example right after it is selected.
    func refresh(_ board: Board, feed: FeedStore, force: Bool = false) {
        guard loop != nil, force || feed.isStale(board) else { return }
        guard force || !feed.refreshing.contains(board.id) else { return }
        let previous = extras[board.id]
        extras[board.id] = Task {
            await withTaskCancellationHandler {
                _ = await previous?.value
            } onCancel: {
                previous?.cancel()
            }
            // A forced refresh follows an edit, so it waits out a running one instead of being dropped.
            while feed.refreshing.contains(board.id), !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
            }
            if Task.isCancelled { return }
            await feed.refresh(board)
        }
    }

    private func pass(boards: BoardStore, feed: FeedStore) async {
        feed.loadFromDisk(boards.boards)
        await refreshIfStale(boards.selectedID, boards: boards, feed: feed)
        if !boards.isFocused {
            await refreshIfStale(boards.paired?.id, boards: boards, feed: feed)
        }
        for id in boards.boards.map(\.id) {
            if Task.isCancelled || boards.isFocused { return }
            // The selection may have moved while another board was loading.
            await refreshIfStale(boards.selectedID, boards: boards, feed: feed)
            await refreshIfStale(id, boards: boards, feed: feed)
        }
    }

    private func refreshIfStale(_ id: UUID?, boards: BoardStore, feed: FeedStore) async {
        guard !Task.isCancelled, let board = boards.board(id), feed.isStale(board) else { return }
        await feed.refresh(board)
    }
}
