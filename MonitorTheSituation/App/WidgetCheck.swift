import Foundation

#if DEBUG
extension WidgetFetcher {
    /// Loads every starter board with live sources and logs how it went, for `-widgetCheck YES`.
    static func checkStarters() async {
        for board in BoardTemplates.starters() {
            let empty = WidgetBook.Entry(id: board.id, name: board.name, code: board.code, updatedAt: nil, headline: "", newCount: 0, stories: [], figures: [], note: "")
            let recipe = WidgetRecipe(board: board, sources: SourceCatalog.builtIn, previous: nil)
            let entry = await shared.load(recipe, onto: empty).entry
            note("CHECK \(Edition.isStore ? "store" : "full") \(board.code): \(entry.updatedAt == nil ? "FAILED" : "ok") \(entry.problem ?? ""), "
                 + "\(entry.stories.count) stories, \(entry.figures.count) figures, note \(entry.note.isEmpty ? "none" : "yes")")
        }
    }
}
#endif
