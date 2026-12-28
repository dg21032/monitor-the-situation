import SwiftUI

/// Swipes between boards. Selection and scroll position are synced one way at a time to avoid loops.
struct BoardPager: View {
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var page: UUID? = nil
    /// Set while the pager follows a selection made elsewhere.
    @State private var isFollowing = false

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(boards.boards) { board in
                    BoardView(board: board, isOnScreen: board.id == boards.selectedID)
                        .containerRelativeFrame(.horizontal)
                        .id(board.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        .scrollDisabled(boards.isFocused)
        // Scroll content is drawn under the safe area, where iPhone Duo keeps its clock.
        .clipShape(Rectangle())
        .onAppear { page = boards.selectedID }
        .onChange(of: page) { _, new in
            pageChanged(new)
        }
        .onChange(of: boards.selectedID) { _, new in
            follow(new)
        }
        .onScrollPhaseChange { _, phase in
            if phase == .idle || phase == .interacting { isFollowing = false }
        }
        .simultaneousGesture(pinch)
    }

    private func pageChanged(_ new: UUID?) {
        guard !isFollowing, !boards.isFocused, let new, new != boards.selectedID else { return }
        boards.select(new)
    }

    private func follow(_ id: UUID?) {
        guard page != id else { return }
        // Without an animation there is no scroll phase to clear the flag.
        isFollowing = !reduceMotion
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            page = id
        }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onEnded { value in
                if value.magnification < 0.8 && !boards.isFocused {
                    shell.sheet = .overview
                }
            }
    }
}
