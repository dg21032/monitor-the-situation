import SwiftUI

/// Pure packing of modules into rows.
enum GridPacker {
    /// Priority first, otherwise the user's order.
    static func ordered(_ modules: [Module]) -> [Module] {
        Priority.allCases.flatMap { priority in modules.filter { $0.priority == priority } }
    }

    /// Fills each row, pulling forward the next fitting module of the same priority.
    static func rows(_ modules: [Module], columns: Int) -> [[Module]] {
        let columns = max(1, columns)
        var waiting = ordered(modules)
        var rows: [[Module]] = []
        while !waiting.isEmpty {
            let first = waiting.removeFirst()
            var row = [first]
            var free = columns - units(first, columns: columns)
            while free > 0, let index = waiting.firstIndex(where: {
                $0.priority == first.priority && units($0, columns: columns) <= free
            }) {
                let next = waiting.remove(at: index)
                free -= units(next, columns: columns)
                row.append(next)
            }
            rows.append(row)
        }
        return rows
    }

    /// Swaps a module with its neighbour of the same priority. Nil when there is none that way.
    static func moved(_ modules: [Module], id: UUID, by step: Int) -> [Module]? {
        guard let index = modules.firstIndex(where: { $0.id == id }) else { return nil }
        let peers = modules.indices.filter { modules[$0].priority == modules[index].priority }
        guard let place = peers.firstIndex(of: index), peers.indices.contains(place + step) else { return nil }
        var result = modules
        result.swapAt(index, peers[place + step])
        return result
    }

    static func units(_ module: Module, columns: Int) -> Int {
        min(module.span.columns, max(1, columns))
    }
}

struct BoardGrid: View {
    let board: Board
    let columns: Int

    @Environment(ShellState.self) private var shell
    @Environment(BoardStore.self) private var boards
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Percent, so that scaling is not rounded away.
    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 100

    init(board: Board, columns: Int) {
        self.board = board
        self.columns = columns
    }

    private struct Row: Identifiable {
        let modules: [Module]
        let id: UUID
    }

    private var effectiveColumns: Int { typeSize.isAccessibilitySize ? 1 : columns }

    private var rows: [Row] {
        let columns = effectiveColumns
        // At accessibility sizes every module gets its own row.
        return GridPacker.rows(board.modules, columns: columns).compactMap { modules in
            modules.first.map { Row(modules: modules, id: $0.id) }
        }
    }

    var body: some View {
        VStack(spacing: Theme.gap) {
            ForEach(rows) { row in
                rowView(row)
            }
        }
    }

    private func rowView(_ row: Row) -> some View {
        let columns = effectiveColumns
        let spans = row.modules.map { GridPacker.units($0, columns: columns) }
        let tallest = row.modules.map(\.span.height).max() ?? ModuleSpan.wide.height
        let height = CGFloat(tallest) * scale / 100 * CGFloat(Theme.heightScale)
        return SpanRow(columns: columns, spans: spans, height: height, spacing: Theme.gap) {
            ForEach(row.modules) { module in
                ModuleTile(module: module, board: board, onOpen: {
                    open(module)
                })
                // Content taller than the tile is cut off instead of drawing over the next row.
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
                .clipped()
                .contentShape(.contextMenuPreview, Rectangle())
                .contextMenu { menu(module) }
            }
        }
    }

    private func open(_ module: Module) {
        shell.detail = ModuleRef(boardID: board.id, moduleID: module.id)
    }

    @ViewBuilder private func menu(_ module: Module) -> some View {
        Button("Open", systemImage: "arrow.up.left.and.arrow.down.right") { open(module) }
        Picker(selection: priority(of: module)) {
            ForEach(Priority.allCases) { priority in
                Text(priority.label).tag(priority)
            }
        } label: {
            Label("Priority", systemImage: "flag")
        }
        .pickerStyle(.menu)
        Picker(selection: span(of: module)) {
            ForEach(ModuleSpan.allCases) { span in
                Text(span.label).tag(span)
            }
        } label: {
            Label("Size", systemImage: "rectangle.expand.vertical")
        }
        .pickerStyle(.menu)
        Button("Move up", systemImage: "arrow.up") { move(module, by: -1) }
            .disabled(GridPacker.moved(board.modules, id: module.id, by: -1) == nil)
        Button("Move down", systemImage: "arrow.down") { move(module, by: 1) }
            .disabled(GridPacker.moved(board.modules, id: module.id, by: 1) == nil)
        Button("Edit board", systemImage: "pencil") { shell.sheet = .editBoard(board.id) }
    }

    private func priority(of module: Module) -> Binding<Priority> {
        Binding(get: { boards.currentModule(module, on: board).priority }, set: { value in
            var changed = boards.currentModule(module, on: board)
            changed.priority = value
            boards.updateModule(changed, on: board.id)
        })
    }

    private func span(of module: Module) -> Binding<ModuleSpan> {
        Binding(get: { boards.currentModule(module, on: board).span }, set: { value in
            var changed = boards.currentModule(module, on: board)
            changed.span = value
            boards.updateModule(changed, on: board.id)
        })
    }

    private func move(_ module: Module, by step: Int) {
        guard var changed = boards.board(board.id),
              let modules = GridPacker.moved(changed.modules, id: module.id, by: step) else { return }
        changed.modules = modules
        boards.update(changed)
    }
}

/// One grid row. The last item stretches to the trailing edge.
private struct SpanRow: Layout {
    let columns: Int
    let spans: [Int]
    let height: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.replacingUnspecifiedDimensions().width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let unit = (bounds.width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        var x = bounds.minX
        for index in subviews.indices {
            let span = index < spans.count ? spans[index] : 1
            let isLast = index == subviews.count - 1
            let width = max(0, isLast ? bounds.maxX - x : unit * CGFloat(span) + spacing * CGFloat(span - 1))
            subviews[index].place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                                  proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}
