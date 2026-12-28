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

    static func units(_ module: Module, columns: Int) -> Int {
        min(module.span.columns, max(1, columns))
    }
}

struct BoardGrid: View {
    let board: Board
    let columns: Int

    @Environment(ShellState.self) private var shell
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
        return SpanRow(columns: columns, spans: spans, height: CGFloat(tallest) * scale / 100, spacing: Theme.gap) {
            ForEach(row.modules) { module in
                ModuleTile(module: module, board: board, onOpen: {
                    shell.detail = ModuleRef(boardID: board.id, moduleID: module.id)
                })
                // Content taller than the tile is cut off instead of drawing over the next row.
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
                .clipped()
            }
        }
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
