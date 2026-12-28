import XCTest
@testable import MonitorTheSituation

final class ShellGridPackerTests: XCTestCase {
    /// Every mix of priority and span, in an interleaved order.
    private func sample(count: Int) -> [Module] {
        let priorities: [Priority] = [.secondary, .primary, .background]
        let spans: [ModuleSpan] = [.small, .wide, .small, .tall, .small]
        return (0..<count).map { index in
            Module(title: "M\(index)", kind: .notes, priority: priorities[(index * 7 / 3) % 3],
                   span: spans[index % spans.count])
        }
    }

    func testNeverDropsOrDuplicates() {
        for count in 0...20 {
            for columns in [1, 2, 4] {
                let modules = sample(count: count)
                let packed = GridPacker.rows(modules, columns: columns).flatMap { $0 }
                XCTAssertEqual(packed.count, modules.count)
                XCTAssertEqual(Set(packed.map(\.id)), Set(modules.map(\.id)))
            }
        }
    }

    func testNeverExceedsColumns() {
        for columns in [1, 2, 4] {
            for row in GridPacker.rows(sample(count: 20), columns: columns) {
                let used = row.reduce(0) { $0 + GridPacker.units($1, columns: columns) }
                XCTAssertLessThanOrEqual(used, columns)
                XCTAssertFalse(row.isEmpty)
            }
        }
    }

    func testKeepsPriorityOrderBetweenRows() {
        for columns in [1, 2, 4] {
            let rows = GridPacker.rows(sample(count: 20), columns: columns)
            for row in rows {
                XCTAssertEqual(Set(row.map(\.priority)).count, 1)
            }
            let priorities = rows.compactMap { $0.first?.priority }
            XCTAssertEqual(priorities, priorities.sorted())
        }
    }

    func testFillsGapWithSamePriority() {
        let a = Module(title: "A", kind: .notes, priority: .primary, span: .small)
        let b = Module(title: "B", kind: .notes, priority: .primary, span: .wide)
        let c = Module(title: "C", kind: .notes, priority: .primary, span: .small)
        let rows = GridPacker.rows([a, b, c], columns: 2)
        XCTAssertEqual(rows.map { $0.map(\.title) }, [["A", "C"], ["B"]])
    }
}
