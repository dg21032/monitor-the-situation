# Monitor The Situation

A modular monitoring terminal for iPhone and iPhone Duo. Boards hold modules (prices, portfolio, news, a tracked situation, media, hazard map, ships and planes, coverage volume, clocks, notes). After each refresh the app files an analysis of what changed.

## Run it

1. Open `MonitorTheSituation.xcodeproj` in Xcode 27.1 or later. The iPhone Duo layout uses iOS 27.1 APIs.
2. Choose your team under Signing & Capabilities.
3. Run on an iPhone or iPhone Duo simulator. Press Cmd-U for the tests.

There are no third-party packages. 

## CI and TestFlight

`CI` builds and tests on an `xcode-27` runner for every push to `main` and every pull request. `Screenshots` runs the app with live data on an iPhone Duo simulator and saves pictures to the `screenshots` branch; run it by hand or push a `shots` branch. Both are skipped while the repository is private.

`TestFlight` runs by hand or when the `testflight` branch is pushed. It registers the app ID, signs, builds and uploads. One-time setup:

1. Add the `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_P8` repository secrets.
2. Run it once. It registers `com.dg21032.monitorthesituation`, then stops if the app doesn't exist yet.
3. Create the app in App Store Connect with that bundle ID, then run it again.

The certificate and profile are kept encrypted on the `signing` branch.

## Data sources

| Module | Source | Key |
| --- | --- | --- |
| Prices, charts, portfolio | Yahoo chart endpoint (unofficial) | None |
| Real-time US stock prices | Finnhub | Optional, in Settings, kept in the Keychain |
| News feed, media | RSS and Atom from each outlet, YouTube channel feeds | None |
| Situation tracker | Google News RSS search | None |
| Hazard map | USGS, NASA EONET | None |
| Ships | Open Waters AIS, with AISHub | None |
| Planes | adsb.lol, ODbL 1.0 | None |
| Daily ships through Hormuz | IMF PortWatch, through straits.live | None |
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
