# Next build: story file, catch-up, follow

About 1,000 lines.

## Saved data

**Do not add a non-optional field to `Board`, `ModuleConfig`, `BoardState`, `SitRep` or `Development`.** Synthesized decoding ignores defaults, so a missing key fails the load, and `BoardStore.init` then saves starter boards over the user's own. This build uses new files instead: `threads-<board uuid>.json` (`[StoryThread]`) and `visits.json` (`[VisitMark]`).

## Owners

| Owner | New files | Edits |
| --- | --- | --- |
| A | `Core/StoryThread.swift`, `Analysis/StoryLedger.swift` | `FeedStore`, `DiskStore`, `OverviewView` |
| B | `Analysis/StoryQuery.swift`, `Tiles/StoryFileView.swift`, `Shell/FollowStoryView.swift` | `SitRepCard`, `BoardTemplates`, `ShellState` |
| C | `Analysis/CatchUpBuilder.swift`, `Stores/VisitStore.swift`, `Tiles/CatchUpCard.swift` | `RootView`, `BoardView`, app entry |

A lands `StoryThread.swift` first, then B the `ShellSheet` cases. C adds both sheets to `RootView`.

## A. Threads

```swift
struct StoryPoint: Codable, Hashable, Sendable { var date: Date; var outletCount: Int; var status: DevelopmentStatus }
struct StoryOutlet: Codable, Hashable, Sendable {
    var name: String
    var title: String
    var url: URL?
    var publishedAt: Date
}
struct StoryTitle: Codable, Hashable, Sendable { var date: Date; var text: String }
struct StoryThread: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var aliases: [String]         // every development id it has had, including `id`
    var firstSeenAt: Date
    var lastSeenAt: Date
    var points: [StoryPoint]      // oldest first
    var outlets: [StoryOutlet]    // earliest published first
    var titles: [StoryTitle]      // oldest first
    var itemIDs: [String]
    func point(at date: Date) -> StoryPoint?   // last at or before `date`
}
enum StoryLedger {
    static func update(_ threads: [StoryThread], with report: SitRep, items: [SignalItem]) -> [StoryThread]
    static func replay(_ reports: [SitRep], items: [SignalItem]) -> [StoryThread]
}
```

`update` rules:
1. Match all developments by alias, then the rest by item overlap of at least half the smaller set, best first. Use each thread once. Otherwise start one at `report.createdAt`.
2. Append a point only if outlet count or status changed. Past 120, remove index 1.
3. Keep each `RulesAnalyzer.outletKey`'s earliest item. Cap at 60.
4. Append a title only if not listed. Cap at 20.
5. Cap `itemIDs` at 120, newest kept. Drop threads unseen for 14 days, then keep the 60 seen last.

`replay` takes reports as stored (newest first), applied oldest first.

`FeedStore` additions:

```swift
private(set) var threads: [UUID: [StoryThread]] = [:]
func thread(_ developmentID: String, on boardID: UUID) -> StoryThread?   // by alias
func prices(for board: Board) -> [String: Double]   // board symbols, plus holdings if it has a portfolio
func forget(_ boardID: UUID)
```

- `loadFromDisk`: load threads, or `replay` the saved reports if there is no file.
- `fileReport`: update threads from `draft`, not the model rewrite, then save.
- **Fix with this work:** `refreshedAt` is set even when every load failed. Set it only if a network module loaded, or the board has none. Use in-memory attempt times in `isStale`, so failures do not retry every 15 seconds.
- `forget`: clear state and threads, delete both files with a new `DiskStore.remove(_ name: String)`, and stop a running refresh from saving. `OverviewView` calls it after `boards.delete`.

## B. Story file and follow

```swift
struct StoryQuery: Equatable, Sendable {
    var search: String    // news search
    var subject: String   // volume, media, tracked terms
    static func suggest(title: String, titles: [String]) -> StoryQuery
}
// StoryFileView and FollowStoryView: init(boardID: UUID, storyID: String)

// ShellSheet
case story(boardID: UUID, storyID: String)
case followStory(boardID: UUID, storyID: String)

// BoardTemplates
static func following(name: String, query: StoryQuery, note: String) -> Board
```

`suggest`: never use `Development.keywords`. They are stemmed ("seiz"). Use original words. Compare them, and skip stopwords, with `StoryClusterer().keywords(in:)`.
- Subject: the longest phrase of 2 to 4 words in at least two titles and half of them, starting and ending on a keyword, with one word that is not generic. Otherwise the word in most titles, earliest in `title` on a tie.
- Search: the subject plus the two next most common words, or one after a phrase.
- Strip possessives, quotes and OR. If nothing is left, use `title`.

`following` starts from `evolving(name:query:)`, uses `subject` for `trackedTerms` and the volume and media queries (they match strictly), and puts `note` ("Split from Favorites on 28 Dec.") in the notes module.

`StoryFileView`: headline, `StatusTag`, "Earliest on file: X, 2:10 PM", a step line chart of `outletCount`, outlets in order with links, "Lead headline over time" if there are several, and "Follow this story". With one point, skip the chart.

`FollowStoryView`: editable name and queries, then Create. Create turns focus off, adds the board and closes the sheet.

`SitRepCard`: when a development is open and has a thread, show "Open story file" above its sources.

## C. Catch-up

```swift
struct VisitMark: Codable, Hashable, Sendable {
    var boardID: UUID
    var leftAt: Date
    var prices: [String: Double]
}
struct CatchUp: Equatable, Sendable {
    enum Change: Equatable, Sendable { case new, rose, grew(from: Int, to: Int), quieter }
    struct Story: Identifiable, Equatable, Sendable {
        var id: String
        var title: String
        var outletCount: Int
        var change: Change
    }
    struct Move: Identifiable, Equatable, Sendable {
        var symbol: String
        var percent: Double
        var id: String { symbol }
    }
    var since: Date
    var isChecked: Bool    // a refresh succeeded after `since`
    var stories: [Story]
    var moves: [Move]
}
enum CatchUpBuilder {
    static func make(mark: VisitMark, latest: SitRep?, threads: [StoryThread],
                     prices: [String: Double], refreshedAt: Date?) -> CatchUp
}
@MainActor @Observable final class VisitStore {
    init(store: DiskStore = .shared)
    private(set) var anchors: [UUID: VisitMark]   // cards showing
    func arrive(_ boardID: UUID, now: Date = .now)
    func leave(_ boardID: UUID, prices: [String: Double], now: Date = .now)
    func dismiss(_ boardID: UUID)
}
// CatchUpCard: init(board: Board)
```

Builder: ignore `latest` unless newer than `leftAt`. For each development, take its thread's `point(at: leftAt)`.
- No point: `.new` if the thread's first point is `.new`, else `.rose` ("Now a top story").
- More outlets than then: `.grew`.
- `.fading` now and not then: `.quieter`.
- Otherwise leave it out.

Keep report order, at most five stories. Moves: 1% or more, at most three, largest first. Skip an old price of zero.

`arrive` does nothing during a visit. Otherwise it anchors a mark at least 30 minutes old. `leave` replaces the mark and ends the visit.

`RootView`: after `refresher.start`, arrive at the selected board. On `.background`, leave it. On a selection change, do both. Ignore `.inactive`. Add a DEBUG argument `-away 180` that backdates the mark.

`BoardPane` shows the card above the summary bar for the selected board only. Texts: "Checking for changes" while unchecked and refreshing, "Could not check for changes" while unchecked and idle, "Nothing new since 8:10 AM" when empty. Tapping a story opens it.

## Tests

- `StoryLedgerTests`: alias match keeps the id; overlap adds an alias; no shared threads; unchanged report adds no point; earliest outlet item wins; outlet editions merge; caps and 14 day removal; `replay` equals repeated `update`.
- `StoryQueryTests`: shared phrase; single title falls back to a word; no stems; no possessives.
- `CatchUpBuilderTests`: each change kind; unchanged; old report gives no stories; price limit, order and zero; failed refresh is unchecked.
- `VisitStoreTests`: no mark; 29 and 30 minutes; repeated arrive; dismiss; reload.
- `FeedStoreTests` (fake providers): all loads failing leaves `refreshedAt` nil; one success sets it; a missing threads file triggers replay; `forget` removes files.
