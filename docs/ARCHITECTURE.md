# Situational Awareness Boards: architecture and rules

Native SwiftUI app for iPhone and iPhone Duo. Deployment target iOS 27.0, built with Xcode 27.1 (iOS 27.1 SDK).
Swift 5 language mode. One app module plus a unit test target. No third-party packages.

## Concepts
- **Board**: a set of modules for one topic. *Standing* boards are fixed topics. *Evolving* boards follow one situation by query.
- **Module**: one tile (watchlist, portfolio, chart, feed, situation, media, hazards, volume, clocks, notes). It has a priority (P1 to P3) and a span (half, wide, tall).
- **Dump** (`InfoDump`): the items that were new in one refresh.
- **SitRep**: the analysis filed after each dump. It merges stories across outlets, marks each new / escalating / steady / fading against the previous report, and says what to watch. It is always built by rules first, then rewritten by the on-device model when available.
- **Stream**: the board's timeline. It alternates SitRep, dump, SitRep, dump, newest first.
- **Focus**: holds you on one board. No paging, no strip, no other boards' activity.

## Folders and owners
- `Core`, `Stores`, `Design`: master. Read only for agents.
- `Services`: `FeedClient`, `RSSParser`, `MarketClient`, `HazardClient`, `VolumeClient`, `HTTP`, `KeychainStore`.
- `Analysis`: `RulesAnalyzer`, `ModelWriter`, `StoryClusterer`.
- `Tiles`: `ModuleTile`, one view per kind, `ModuleDetailView`, `SitRepCard`, `StreamView`.
- `Shell`: `RootView`, `BoardPager`, `BoardView`, `BoardStrip`, `OverviewView`, `DuoView`, editors, settings. `App`: entry point, intents.

## Code rules
- **There is no Swift compiler here.** Code must compile first time on Xcode 27.1. Use only APIs you are certain exist, with exact labels. Prefer plain, explicit code. Give closures explicit types where inference is doubtful. Split any `body` over about 40 lines into smaller views or properties. Import every framework used.
- Run `python3 tools/parse_check.py <folder>` until it prints `errors: 0`. It finds syntax errors only, so reread each file afterwards for types, optionals, missing imports, access levels, `Hashable`/`Sendable` needs and argument labels against `Core/*.swift`.
- `@Observable` stores arrive through `.environment(store)` and are read with `@Environment(BoardStore.self) private var boards`. For bindings use `@Bindable`.
- Stores are `@MainActor`. Service and analysis types are `Sendable` structs or `final class`es.
- No force unwraps outside constant URLs. No `print`. Comments only where the reason isn't obvious.

## Design rules
Neo-prime defense look: matte black or bone, hairlines, square corners, Helvetica Neue plus SF Mono figures.
- Use only `Theme`, the `mts*` fonts and the `Design/Components.swift` pieces. No other colors, fonts, corner radii, shadows, gradients, materials or glass.
- `Theme.accent` is only for "live" and "selected". Never decorate with it.
- Sentence case everywhere. No all-caps labels, no fake telemetry, no decorative crosshairs, no lore copy. Board codes (FAV) are the only capitals.
- Figures use `mtsFigure`, `mtsFigureLarge` or `mtsData`. Gains and losses carry a sign as well as color.
- Copy is plain and short. Empty states say what to do next. No em dashes.
- Touch targets are at least 44 pt. Every icon-only button has an `accessibilityLabel`. Respect Reduce Motion.

## iPhone Duo rules
- Branch on size classes, never on orientation, idiom or `UIScreen.main`. The outer display is compact width. The inner display is regular in both.
- Insets can differ per side. Keep controls in the safe area.
- iOS 27.1 only APIs go behind `if #available(iOS 27.1, *)`:
  - `ArrangementView { primary } secondary: { secondary }.arrangementViewStyle(.split)`. Never inside a ScrollView, grid or NavigationSplitView.
  - `.onHingeChange { oldContext, newContext in newContext.hinge }`: `hinge` is optional `DeviceHinge` with `.status` (`.closed`, `.partiallyOpen`, `.fullyOpen`) and `.angle`.
  - `GeometryProxy.reservedRegions(kind: .division)`: elements have `.frame`, `.isActive`. Active only while partly folded.
