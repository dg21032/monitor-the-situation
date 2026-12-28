import SwiftUI

/// Swipes between boards. Selection and scroll position are synced one way at a time to avoid loops.
struct BoardPager: View {
    @Environment(BoardStore.self) private var boards
    @Environment(ShellState.self) private var shell
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var page: UUID? = nil
    /// Set while the pager follows a selection made elsewhere.
    @State private var isFollowing = false
    /// The page really on screen, from the scroll offset.
    @State private var visibleIndex = 0
    @State private var isScrolling = false

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(boards.boards) { board in
                    BoardView(board: board, isOnScreen: board.id == boards.selectedID)
                        .containerRelativeFrame(.horizontal)
                        .id(board.id)
                        // Neighbors are loaded but off screen. VoiceOver moves between boards with the tabs.
                        .accessibilityHidden(board.id != boards.selectedID)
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
            isScrolling = phase != .idle
        }
        .onScrollGeometryChange(for: Int.self) { geometry in
            let count = max(1, boards.boards.count)
            let pageWidth = max(1, geometry.contentSize.width / CGFloat(count))
            return Int(((geometry.contentOffset.x + geometry.contentInsets.leading) / pageWidth).rounded())
        } action: { _, index in
            visibleIndex = index
        }
        .task(id: boards.selectedID) { await settle() }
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

    /// A scroll asked for before the first layout is lost, which would leave one board selected and another showing.
    private func settle() async {
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(450))
            if Task.isCancelled { return }
            guard let id = boards.selectedID, let index = boards.boards.firstIndex(where: { $0.id == id }) else { return }
            if isScrolling { continue }
            if visibleIndex == index { return }
            isFollowing = true
            page = nil
            await Task.yield()
            page = id
            try? await Task.sleep(for: .milliseconds(100))
            isFollowing = false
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
