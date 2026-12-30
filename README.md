# Situational Awareness Boards

The repository, the Xcode project and the bundle ID keep the app's first name, Monitor The Situation.

A modular monitoring terminal for iPhone and iPhone Duo. Boards hold modules (prices, portfolio, news, a tracked situation, media, hazard map, ships and planes, coverage volume, clocks, notes). After each refresh the app files an analysis of what changed.

## Run it

1. Open `MonitorTheSituation.xcodeproj` in Xcode 27.1 or later. The iPhone Duo layout uses iOS 27.1 APIs.
2. Choose your team under Signing & Capabilities.
3. Run on an iPhone or iPhone Duo simulator. Press Cmd-U for the tests.

There are no third-party packages. 

## One Mac for everything

Work happens on `dev`; `main` holds what was released. One session on one Mac builds, runs the tests, takes pictures and waits for the next push, so only its start waits for a runner. `tools/shots.txt` lists the pictures and `tools/ui_tests.txt` the screen tests to run.

The session is started by hand from the repository that holds the App Store Connect key, with its `monitor-testflight.yml` workflow. Results are on that repository's `monitor-results` branch. `Mac` in this repository does the same once the `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_P8` secrets are added here.

There are two editions of the same app. The full one has news outlets, Google News search and Yahoo prices, and is for testing only. The store edition (`EDITION_FLAGS=STORE_EDITION`, see `Core/Edition.swift`) has only sources that allow it, and leaves the rest to the user's own feeds and key.

To upload, put `[testflight]` (full) or `[appstore]` (store edition, with new store pictures) in the commit message. It uploads only if the tests pass.

## Data sources

| Module | Source | Key |
| --- | --- | --- |
| Prices, charts, portfolio | Yahoo chart endpoint (unofficial) | None |
| Real-time US stock prices | Finnhub | Optional, in Settings, kept in the Keychain |
| News feed, media | RSS and Atom from each outlet, YouTube channel feeds | None |
| Situation tracker | Google News RSS search | None |
| Hazard map | USGS, NASA EONET | None |
| Ships, test version | Open Waters AIS, with AISHub (non-commercial) | None |
| Ships, App Store version | hormuz.data-tracking.net and Fintraffic, CC BY 4.0. `config/sources.json` on `main` can switch them off | None |
| Planes | adsb.lol, ODbL 1.0 | None |
| Daily ships through Hormuz | IMF PortWatch, through straits.live. App Store version: hormuz.data-tracking.net | None |
| Coverage volume | GDELT | None |

Yahoo's endpoint is undocumented and can change or stop. Its terms, and Google News RSS terms, are worth checking before any App Store release. To swap a source, write a new type for the matching protocol in `Core/Contracts.swift` and pass it in `App/MonitorTheSituationApp.swift`.

## How the analysis works

1. Each refresh collects the items that were not there before (a dump).
2. `StoryClusterer` groups items that tell the same story, using weighted word overlap in titles and lead sentences.
3. `RulesAnalyzer` scores each story, compares it with the previous report, and marks it new, escalating, steady or fading.
4. `ModelWriter` rewrites the text with the on-device Apple model when one is available. The rewrite is dropped if it contains a number that the data does not.

The Stream shows reports and dumps in turn, newest first.

## Not in this version

- Background refresh and push alerts. Boards refresh only while the app is open.
- Home Screen widgets, iCloud sync, brokerage account linking.

See `docs/ARCHITECTURE.md` for structure and rules.
