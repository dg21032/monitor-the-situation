# Build 3: terminal depth, themes, iPhone Duo

Branch `build3`. Read `ARCHITECTURE.md` first. Its design and code rules hold, with the changes below.

## Shared groundwork, already landed. Do not change it
- `Core/Company.swift`, `Core/EconomicEvent.swift`, `Core/WorldMarkets.swift`, `Core/AlertRule.swift`; protocols in `Core/Contracts.swift`; `Stores/DeskStore.swift` (companies, search, calendar; in the environment).
- `Quote.bars: [PriceBar]?`, `ChartRange.fiveYears`, `Board.tint: String?`, `ModuleKind` cases `compare`, `world`, `calendar`, and every switch over them.
- `ShellSheet` cases `.company(symbol:)`, `.command`, `.alerts`, `.themes`, routed in `RootView`.
- `FeedStore.onRefresh`, called after each successful refresh.
- The board's analysis timeline is now called **Brief**, never Stream.
- `MonitorTheSituationUITests` target.

## Owners. Edit only your files
| Owner | Files |
| --- | --- |
| Company | `Services/CompanyClient.swift`, `Services/SymbolSearchClient.swift`, `Tiles/CompanyView.swift`, `Services/MarketClient.swift` (bars), `Tiles/WatchlistTile.swift` (tap a row) |
| Command | `Analysis/CommandParser.swift`, `Shell/CommandBarView.swift`, `Tiles/WorldTile.swift` (`WorldTile`, `WorldDetail`) |
| Charts | `Analysis/ChartMath.swift`, `Tiles/CompareTile.swift` (`CompareTile`, `CompareDetail`), `Tiles/ChartTile.swift`, `Analysis/PortfolioMath.swift`, `Tiles/PortfolioTile.swift` |
| Calendar | `Services/CalendarClient.swift`, `Tiles/CalendarTile.swift` (`CalendarTile`, `CalendarDetail`) |
| Alerts | `Analysis/AlertEvaluator.swift`, `Stores/AlertStore.swift`, `Shell/AlertsView.swift`, `App/MonitorTheSituationApp.swift`, `Info.plist` |
| Theme | `Design/*`, `Shell/ThemeSettingsView.swift`, `Shell/SettingsView.swift`, `Shell/BoardEditorView.swift` (board color) |
| Shell | `Shell/RootView.swift`, `CompactShell`, `DuoShell`, `BoardPager`, `BoardStrip`, `BoardView`, `BoardGrid`, `FoldSplit`, `ModuleFocusView`, `OverviewView`, `NewBoardView`, `MonitorTheSituationUITests/*` |

Tests go in `MonitorTheSituationTests/<Feature>Tests.swift`, owned by the feature's owner.

## Names others rely on
`CompanyView(symbol: String)`, `CommandBarView()`, `AlertsView()`, `ThemeSettingsView()`, `CompanyClient()`, `SymbolSearchClient()`, `CalendarClient()`, `CompareTile(module:board:)`, `CompareDetail(module:)`, `WorldTile(module:board:)`, `WorldDetail(module:board:)`, `CalendarTile(module:)`, `CalendarDetail(module:)`. Sheets own a `NavigationStack` with a title and a Done or Cancel button. Open one sheet from another by setting `shell.sheet`.

## Apple's rules for iPhone Duo that we now follow
- The system owns bars. Toolbar items live in a `NavigationStack` toolbar as `Label`s with a title and a symbol, so Duo can move them to its side column and overflow them. Avoid text-only toolbar buttons. The ellipsis is only for the system overflow menu.
- Two layouts only: compact and regular width. No fixed widths tied to a display. Same features and state on both.
- Grids on the inner display use an even number of columns. Panes sit in `ArrangementView`, with navigation outside it.
- When folding, move only what must move.
- Insets are asymmetric and can switch sides in Split View. Never assume equal insets.

## Apple platform rules
- Dynamic Type to the largest accessibility size, VoiceOver labels, 44 pt targets, 4.5:1 text contrast, Reduce Motion, Increase Contrast, Differentiate Without Color.
- Ask for notification permission only when the user turns an alert on, after saying why.
- Prices are delayed and are not investment advice. Say so where money decisions are close.
- Never add a non-optional stored property to a type already saved on phones.

## Compiler notes (Xcode 27.2, Swift 5 mode)
`@State` is a macro: give it an inline default, or assign `_x = State(initialValue:)` in `init`, never both. No Swift compiler exists in this workspace. Run `python3 tools/parse_check.py MonitorTheSituation MonitorTheSituationTests MonitorTheSituationUITests`, then reread your files as the compiler would. Make no git changes.
