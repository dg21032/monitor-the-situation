# Roadmap

## Point of view

X is faster. Apple News is broader. A brokerage app is where the money is. None of them remembers what you already know. This app does something else: it keeps a file on each situation, tells you what changed since you last looked, and tells you when nothing did. So the next work is memory and comparison, not more tiles. Today a busy board keeps only 40 reports, about two hours at a 3 minute refresh, and each report compares itself only with the one before. That is the gap to close first.

Size: S is under 250 lines, M is 250 to 600, L is more.

## Ranked features

### 1. Story file (M) **NEXT**
- **Sees:** Tap a story in a report. A page shows when each outlet picked it up, a line of outlet count over time, and how the lead headline changed.
- **Why:** It turns "escalating" from a tag into evidence.
- **Touches:** new `StoryThread`, `StoryLedger`, `StoryFileView`; `FeedStore`, `SitRepCard`.
- **Risk:** The earliest outlet we hold is not always the origin. The copy must say "earliest on file".

### 2. Since you last looked (S) **NEXT**
- **Sees:** After 30 minutes away, one card on top of the board: new stories, stories that grew ("4 to 11 outlets"), stories going quiet, and price moves since you left. Or "Nothing new since 8:10 AM".
- **Why:** It is the reason to open the app, and permission to close it.
- **Touches:** new `CatchUpBuilder`, `VisitStore`, `CatchUpCard`; `RootView`, `BoardPane`.
- **Risk:** A failed refresh must never read as "nothing new".

### 3. Follow this story (S) **NEXT**
- **Sees:** A button in the story file opens a filled-in form, then a new evolving board for that story.
- **Why:** Situations start inside general feeds. Today you must notice one and type a query.
- **Touches:** new `StoryQuery`, `FollowStoryView`; `BoardTemplates`.
- **Risk:** A bad query returns nothing. The user can edit it first.

### 4. Figures that disagree (M)
- **Sees:** On a story: "Outlets differ: 21 killed (BBC), 30 killed (NPR)", each linked to its article.
- **Why:** Early numbers conflict. This is analysis between dumps.
- **Touches:** new `FigureComparer`; `Development` (optional field), `StoryFileView`.
- **Risk:** False conflicts when a toll simply rises. Compare the same noun only, and show times.

### 5. Watch conditions (M)
- **Sees:** Rules on a board, such as "any story reaches 6 outlets", "NVDA moves 3%" or "ceasefire appears". A hit is pinned in the Stream.
- **Why:** You state what matters once and stop checking.
- **Touches:** new `WatchRule` and evaluator; `FeedStore`, `BoardEditorView`, `StreamView`.
- **Risk:** Works only while the app is open until feature 6 ships.

### 6. Background check and local alerts (M)
- **Sees:** A notification when a watch condition is met.
- **Why:** It makes feature 5 useful with the app closed.
- **Touches:** `Info.plist`, app scene, `FeedStore` (a short refresh path).
- **Limit:** iOS decides when to run it, and allows [up to 30 seconds](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app). Checks can be hours apart. Never call them real-time. Needs a real iPhone to test. Prompt alerts would need a server.

### 7. Ask Siri for a brief (S)
- **Sees:** "What changed on Markets?" gets a two sentence spoken answer.
- **Why:** The analysis works without the screen.
- **Touches:** `OpenBoardIntent.swift`, reusing `CatchUpBuilder`.
- **Limit:** The answer is as old as the last refresh, so it must say the time.

### 8. Links between boards (M)
- **Sees:** "Also on Markets" on a story, and "CL=F is up 3.1%" beside a Hormuz story, if you linked that symbol to the board.
- **Why:** The useful insight often sits between two topics.
- **Touches:** new `BoardLinker`; `Board` (optional linked symbols), `OverviewView`.
- **Risk:** It must show timing only, never claim a cause.

### 9. Ask this board (M)
- **Sees:** A question box in the Stream. Answers cite items held on the board.
- **Why:** It is faster than reading 100 headlines.
- **Touches:** new `BoardAnswerer` using Foundation Models; `StreamView`.
- **Risk:** Made-up answers. Refuse any answer with no valid citation. Works on supported devices only. Apple also offers [a larger model on Private Cloud Compute](https://developer.apple.com/wwdc26/guides/ios/) to small developers, but board text would then leave the phone.

### 10. Home and Lock Screen widget (M)
- **Sees:** One board's headline, status and report time.
- **Why:** A glance.
- **Touches:** new widget target; `DiskStore` location; signing.
- **Limit:** iOS limits widget updates, so a widget can be an hour or more behind. Built: widgets load their board by themselves about every 30 minutes, or when someone taps refresh (`Shared/WidgetFetcher.swift`). The app hands them each board's topics and feeds through the keychain.

## Not worth doing

- **More data tiles** (flights, ships, weather, social). They add noise, and most good sources need keys or restrict reuse.
- **Bias or reliability ratings.** [Ground News](https://apps.apple.com/app/1324203419) already labels bias. Ours would be opinion.
- **A conflict map placed from headlines.** Guessing coordinates from text gives false precision.
- **Brokerage linking.** It needs a server, a paid aggregator and a security review, for numbers you can type once.
- **Live Activities for news.** Without a push server they go stale once the app is suspended.
- **Full article text in the app.** Publisher terms, paywalls and constant repair.
- **iCloud sync now.** It adds an entitlement and merge conflicts for one user on one phone.
