# Phone District-style pages and swipeable cards — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the approved design on the iPhone app and the Android phone app.

**Architecture:** The rules (what a row holds, where it stands, what a drag does) are small pure types with tests; views read them. The swipeable card is an overlay in the tabs' root, not a navigation page; its full page is the existing title page, pushed, which remembers the card it came from.

**Tech Stack:** SwiftUI (iOS 26), Swift Testing; Kotlin, Jetpack Compose, JUnit.

**Spec:** [docs/superpowers/specs/2027-01-02-phone-district-look-design.md](../specs/2027-01-02-phone-district-look-design.md). Mockups: `.superpowers/brainstorm/85686-1798875478/content/`.

## Global Constraints

- The Mac, TV and Windows apps do not change. `ios/Sources/HarborPhone/Shared/` is symlinked into the Mac's `HarborUI`; put new code in phone-only files. A hook added to a shared file must do nothing on the Mac. Never touch `android-tv/app/` (another session's uncommitted work).
- Never commit `android-tv/phone/standin/pics`, `state.json` or `cartoon.png`.
- The new Home row's key is exactly `because-you-watched` on both platforms. Its heading is `tr("Because you watched {title}")`.
- A child profile gets: title, glow, hero card. No new row, no card on tap.
- Words go through `tr`; new keys get all 15 translations in `macos/Harbor/Strings/own.json`, then `node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-strings.mjs` (and `--check`). No "Mac", "iPhone" or "click" in phone strings.
- No new colours or fonts. `Motion` values for animation. Every appearance has a transition.
- One heavy build at a time; shut simulators and emulators down when done.
- iPhone tests: `TEST_RUNNER_HARBOR_SERVICE_URL=http://127.0.0.1:9 TEST_RUNNER_HARBOR_RELAY_URL=ws://127.0.0.1:9 xcodebuild test -project ios/HarborPhone.xcodeproj -scheme Harbor -destination "platform=iOS Simulator,name=iPhone 17" -derivedDataPath ios/DerivedData -only-testing:HarborPhoneTests`
- Android tests (in `android-tv/`, `JAVA_HOME=/opt/homebrew/opt/openjdk@17`): `./gradlew -q :phone:testDebugUnitTest :shared:testReleaseUnitTest :phone:assembleDebug`
- Commit after each task; never push.

## Review Focus

- A PIN locks movies or shows while a card or the new row is up: nothing locked stays visible, in the row, its heading, the deck or after relaunch.
- A profile switches while a card is open or a recommendations request is in flight: nothing of the old profile appears.
- Offline, or TMDB fails: Home shows no empty "Because you watched" heading; a card shows its still and what is known.
- A deck of one title, and a row that gains titles while the card is open: swiping neither crashes nor jumps.
- A sideways drag must not close the card, and a scroll inside the full page must not pop it.

---

## iPhone (`P` = `ios/Sources/HarborPhone`, tests in `ios/Tests/HarborPhoneTests`)

### Task 1: "Because you watched" row

**Files:** Create `P/Base/BecauseYouWatched.swift`, `ios/Tests/HarborPhoneTests/BecauseTests.swift`. Modify `P/Pages/Home/HomeParts.swift`, `P/Pages/Home/HomePage.swift`.

**Produces:**

- `enum Because { static let key = "because-you-watched"; static let least = 5; static let tries = 3 }`
- `static func seeds(_ history: [LibraryEntry], held: Set<Place>) -> [LibraryEntry]` — newest first (begun or finished), one per title, no held ones, at most `tries`.
- `static func picks(_ recommended: [TitleRef], seed: String, seen: SeenTitles, held: Set<Place>) -> [TitleRef]` — drops the seed, the watched and the held; empty when fewer than `least` remain.
- `static func place(_ parts: [HomePart], look: HomeArrangement) -> [HomePart]` — if `key` is in `look.order` it stays where the order says; else it follows the first unranked title row, before `.series`; with no such row, last.

- [ ] Write tests: `seedsAreNewestFirstOncePerTitle`, `heldSeedsAreSkipped`, `picksDropTheSeedTheWatchedAndTheHeld`, `underFivePicksIsNoRow`, `placedAfterTheFirstUnrankedRow`, `theProfilesOrderWins`, `hiddenRowIsNotShown`, `aChildGetsNone`.
- [ ] Run, expect failure (no `Because`).
- [ ] Implement. Recommendations: `Tmdb.extras(b.tmdbKey, Meta(id:type:), region:, options:)`, first `recommended` of `related`. No key, child, or failure: no row. Take the row in with `app.homeTakes` so `HomeRowsPage` offers it (hide, reorder; a rename still wins); mark it `whole` so it is neither made the Top 10 nor de-duplicated; ask again when the newest seed, `heldTitles` or the profile changes, and drop a late answer for another profile. It must not be stored for the next launch.
- [ ] Run tests, expect pass. Commit `feat(ios): a "Because you watched" row on Home`.

### Task 2: Home's look

**Files:** Modify `P/Pages/Home/HomePage.swift`, `HomeParts.swift`, `P/Look/Hero.swift`, `Shelf.swift`, `Cards.swift`. Create `P/Look/Feature.swift`. Test `ios/Tests/HarborPhoneTests/HomeLookTests.swift`.

**Produces (later tasks reuse all):**

- `func heroHeight(_ page: CGFloat) -> CGFloat` → `max(500, (page * 0.72).rounded())`
- `struct ContinueSplit { var lead: ContinueItem?; var tiles: [ContinueItem] }`, `init(_ items: [ContinueItem])` — one lead, at most two tiles.
- `struct ContinueLead: View` (`kind:`, `title:`), used instead of `ContinueShelf` on Home and feeds; the heading opens the full list when there are more than one.
- `static func seeAllAfter(_ parts: [HomePart]) -> String?` — id of the first unranked title row that is not `Because.key`.
- `struct SeeAllButton(title: String, go:)` (`tr("See all {name}")`), `struct FeatureCard(title: TitleRef, go:)`.

- [ ] Tests: `continueSplitTakesOneAndTwo`, `continueSplitOfOneHasNoTiles`, `seeAllSkipsRankedAndBecauseRows`, `heroIsSeventyTwoPercent`.
- [ ] Run, fail. Implement the rules, then the views after mockup B: large "Home" with the face, `SearchGlow` in the profile colour, hero as a rounded inset card (still playing its trailer, `heroNames` kept right), lead and tiles, "See all" button, the because row as `FeatureCard` then the rest as posters, collection covers of up to three pictures. A child keeps its rows.
- [ ] Run, pass. Commit `feat(ios): Home in the new look`.

### Task 3: Swipeable cards

**Files:** Create `P/Pages/Title/CardDeck.swift`, `CardDeckPage.swift`, `ios/Tests/HarborPhoneTests/CardDeckTests.swift`. Modify `P/Base/Way.swift`, `P/Pages/MainTabs.swift`, `P/Look/Shelf.swift`, `Cards.swift`, `P/Pages/Trailers/TrailerStage.swift`, `P/Pages/Title/TitlePage.swift`, `HomePage.swift`, `DiscoverPage.swift`.

**Produces:**

- `struct CardDeck: Equatable { var titles: [TitleRef]; var index: Int; let row: String; init?(titles:, at id: String, row:); mutating func takes(_ latest: [TitleRef]) }` — `takes` keeps the shown title in the middle.
- `enum CardDrag { enum End { case open, close, stay }; static func end(moved: CGSize, predicted: CGSize, height: CGFloat) -> End }` — sideways-dominant is `stay`; past 18 % of the height up is `open`, down is `close`; a flick's predicted distance counts.
- `Way.deck: CardDeck?`; cleared by `startOver` and when a lock holds its titles.
- An opt-in for a shelf or wall: environment value `\.opensDeck` carrying the row id, its live titles and `goesOn`. Without it a tap behaves as today.

- [ ] Tests: `deckStartsAtTheTappedTitle`, `newTitlesKeepTheShownOne`, `oneTitleDeck`, `sidewaysDragStays`, `longPullUpOpens`, `flickDownCloses`, `smallDragStays`, `lockClosesTheDeck`, `aChildHasNoDeck`.
- [ ] Run, fail. Implement. Overlay in `MainTabs`, neighbours' edges visible, paged sideways; middle card reuses `TitleDesk`, `TitleButtons`, `TitleShare`, `playsTrailer(after: .seconds(1), rests: isMiddle)` — the stage needs to allow a deck over pushed pages, and the pages behind must stop their trailers and hero turning. Up pushes the title page (marked as from the deck); back, or a pull down at its top, restores the deck. Haptics with `sensoryFeedback`: `.selection` on a new card, `.impact(weight: .light)` when a drag crosses a threshold. VoiceOver: "Next title", "Previous title", "Close". Reduce Motion: fade.
- [ ] Opt in Home's title rows and the because row, and Discover's title rows (posters wall comes in Task 6).
- [ ] Run, pass. Commit `feat(ios): swipeable title cards from Home and Discover`.

### Task 4: Movies, Shows, Anime

**Files:** Modify `P/Pages/Discover/FeedPage.swift`; test in `HomeLookTests.swift`.

- [ ] Test `feedSeeAllSkipsTheTen`. Implement: rounded hero, `ContinueLead` where the page has Continue Watching, "See all" after the first unranked row, rows opt in to the deck; a child's page gets only the hero card. Run, commit `feat(ios): Movies, Shows and Anime take Home's look`.

### Task 5: Discover and Library

**Files:** Modify `P/Pages/Discover/DiscoverPage.swift`, `P/Pages/Library/LibraryPage.swift`; test `ios/Tests/HarborPhoneTests/DoorsTests.swift`.

**Produces:** `static func doors(_ places: [Place]) -> [[Place]]` — columns/rows with no hole: four → `[[movies],[shows,anime],[collections]]`; a missing one closes up (define by test for 1–4 places).

- [ ] Tests for `doors` with 4, 3 (each one missing) and 1 places. Implement Discover after the mockup (doors, award cards with `sub`, canon panel, studio/network chips with logos) and Library (large Watchlist card with three posters, four tiles from `LibraryLine.lines`, missing ones closing up, one column at accessibility text sizes). Both get large title and glow. Run, commit `feat(ios): Discover and Library in the new look`.

### Task 6: "See all" pages

**Files:** Modify `P/Pages/Lists/GridPage.swift`, `P/Pages/Discover/ServicePage.swift`; test in `HomeLookTests.swift`.

**Produces:** `enum WallHead { static func feature(_ items: [TitleRef]) -> (head: TitleRef?, rest: [TitleRef]) }` — head only when at least four items.

- [ ] Tests `featureNeedsFourItems`, `featureIsTheFirst`. Implement: `RowPage`, `CataloguePage`, narrowed `FilterPage`, Home rows and a service's full list get large title, feature card and deck taps; `OwnListPage` gets a large first entry and compact lines. Curated, award and rows-style pages keep their layout (their rows opt in to the deck). Run all iPhone tests, commit `feat(ios): the "see all" pages`.

### Task 7: Strings and a look on the simulator

- [ ] Add translations, generate, `--check`. Run the app with stand-ins on a simulator, go through every page and gesture, screenshot, fix what differs from the spec. Shut the simulator down. Commit.

## Android phone (`A` = `android-tv/phone/src/main/java/app/harbor/phone`, `S` = `android-tv/shared/src/main/java/app/harbor`)

The same rules with the same names and the same test cases, in Kotlin; tests in `android-tv/phone/src/test/java/app/harbor/phone/`.

### Task 8: "Because you watched" row

**Files:** Create `S/core/home/Because.kt`, `phone/src/test/.../BecauseTest.kt`. Modify `S/core/home/HomeModel.kt`, `A/pages/home/BrowseSession.kt`, `AppBrowse.kt`, `HomePage.kt`.

- [ ] Task 1's tests in Kotlin, fail, implement. History is `BrowseHost.finished()` with `continueWatching`, ordered by date. Recommendations: `TmdbBrowse.titles("movie|tv/$n/recommendations", kind).cards()`, number from `byImdb` or a `tmdb:` id, skip kitsu and mal; apply `shown`, `allowed`, `heldBy` (seed, titles and heading). The row is in `choices`, built like `trackerRows`, excluded from `HomeContent.text()`, refreshed when the seed, locks or profile change. Commit.

### Task 9: Home's look — Task 2 in Compose (`A/look/Hero.kt`, `Shelf.kt`, `Cards.kt`, new `Feature.kt`, `PageFrame`'s `glow`). Commit.

### Task 10: Swipeable cards

**Files:** Create `A/pages/title/CardDeck.kt`, `CardDeckPage.kt`, `CardDeckTest.kt`. Modify `A/base/Way.kt`, `A/pages/MainTabs.kt`, `A/look/Cards.kt`, `Shelf.kt`, `A/pages/title/TitlePage.kt`.

- [ ] Task 3's tests, fail, implement. `HorizontalPager` with content padding (edge-back stays free); `BackHandler`/predictive back closes; `PlaysTrailer(afterMs = 1000)` with its own rest condition (do not add the deck to `way.covered`; pages behind get `LocalInFront = false`); `LocalHapticFeedback` for both taps; deck taps opt-in through a CompositionLocal; `CardPlaces` lifted or passed so the card can return to its poster. Commit.

### Task 11: Movies, Shows, Anime, Discover, Library — Tasks 4 and 5 (`A/pages/discover/FeedPage.kt`, `DiscoverPage.kt`, `A/pages/library/LibraryPage.kt`). Commit.

### Task 12: "See all" pages — Task 6 (`A/pages/lists/GridPage.kt`). Commit.

### Task 13: Emulator

- [ ] Run on `harbor_phone` (read-only: the image holds a real account) with `phone/standin`, go through every page and gesture, screenshot, fix. Close the emulator. Commit.

### Task 14: Review

- [ ] One fresh reviewer over the whole range with the Review Focus above; fix Critical and Important findings with a failing test first. Report to the user. No release without their yes.
