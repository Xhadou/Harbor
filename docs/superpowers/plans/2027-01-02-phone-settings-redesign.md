# Phone Settings Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Settings in the iPhone and Android phone apps opens as a full page, with a profile header, three shortcuts and tiles.

**Architecture:** Each app gets a small pure "hub" model (which tiles, in which groups, saying what) and a view that draws it in place of today's first list. The sheet around Settings becomes a page that slides in over the tabs. Inner pages, the PIN pad and search results keep their logic.

**Tech Stack:** SwiftUI (iOS 26), Jetpack Compose.

**Spec:** `docs/superpowers/specs/2027-01-02-phone-settings-redesign-design.md`

## Global Constraints

- No setting is added, removed or changed. The Mac, TV and Windows apps don't change (`android-tv/app/` is not touched).
- Shortcuts: Profiles, Addons, Trackers.
- Groups: **Watching** `playback` (wide), `subtitles`, `languages`, `home`, `titles`. **Connected** `harbor`, `stremio`, `sources`, `metadata`. **This device** `storage`, `usage`, `advanced`, `about`.
- The group is called "This device", not the spec's "This phone": iPads run the app too.
- A group with an odd number of tiles makes its first one wide. `playback` is always wide, which leaves Watching's other four in pairs.
- Tile columns: 1 with large text, 4 from 700 pt/dp of width, else 2.
- Glow: the profile's colour, from the top edge, fading to black.
- Motion: slides in from the trailing side; a fade under Reduce Motion. Use `Motion.open` / `Motion.close`.
- New words go through `tr` / `trKey` and have every translation the apps ship.

## What a tile says

| Page | Says |
|---|---|
| `playback` | the chosen `instantPlay` option: "Instant" / "Pick a source" |
| `subtitles` | "Off" if `subtitlesOffByDefault`, else the first of `preferredSubLangs`, else nothing |
| `languages` | the display language's own name |
| `harbor` | `@username` |
| `sources` | the chosen `streamSort` option: "Loaf ranking" / "Addon order" |
| `metadata` | "TMDB" with a TMDB key, else nothing |
| `about` | the version |
| all others | nothing |

Storage says nothing: its size has to be measured, and this page shouldn't wait for it.

## Review Focus

1. Large text: tiles go to one column and no word is cut off.
2. A long translation (German) in a half-width tile: two lines, then an ellipsis, and both tiles of a pair stay the same height.
3. Profile switched or signed out while Settings is open: the page goes, and the next one starts at its first page.
4. A link to one setting (`metadata`) while a PIN is asked: pad first, then that page, and back leads to the first page.
5. A question, notice or sheet raised from Settings (connect a tracker, recovery key, TV setup) still appears over the page.

---

## iPhone

### Task 1: Hub model

**Files:** Create `ios/Sources/HarborPhone/Pages/Settings/Hub.swift`; Test `ios/Tests/HarborPhoneTests/SettingsHubTests.swift`

**Interfaces:** Produces
```swift
struct SettingsHub {
    struct Group: Equatable { let title: String; let ids: [String] }
    static let shortcuts: [String]
    static func groups(stremio: Bool, usage: Bool) -> [Group]
    static func wide(_ ids: [String]) -> String?
    static func columns(width: CGFloat, bigText: Bool) -> Int
    @MainActor static func now(_ id: String, _ app: AppModel) -> String?
}
```

- [ ] **Step 1: Write the failing tests**

```swift
@Test func groups() {
    let g = SettingsHub.groups(stremio: true, usage: true)
    #expect(g.map(\.ids) == [["playback", "subtitles", "languages", "home", "titles"], ["harbor", "stremio", "sources", "metadata"], ["storage", "usage", "advanced", "about"]])
    #expect(SettingsHub.groups(stremio: false, usage: false).map(\.ids).dropFirst() == [["harbor", "sources", "metadata"], ["advanced", "about"]])
}
@Test func wideAndColumns() {
    #expect(SettingsHub.wide(["harbor", "sources", "metadata"]) == "harbor")
    #expect(SettingsHub.wide(["advanced", "about"]) == nil)
    #expect(SettingsHub.columns(width: 390, bigText: false) == 2)
    #expect(SettingsHub.columns(width: 820, bigText: false) == 4)
    #expect(SettingsHub.columns(width: 820, bigText: true) == 1)
}
```
Add `now` cases on the test model used by `SettingsTests`: `instantPlay` true gives "Instant"; `subtitlesOffByDefault` true gives "Off"; `streamSort` "addon" gives "Addon order"; `now("advanced", app) == nil`.

- [ ] **Step 2:** Run the command below. Expected: FAIL, `SettingsHub` not found.

```sh
TEST_RUNNER_HARBOR_SERVICE_URL=http://127.0.0.1:9 TEST_RUNNER_HARBOR_RELAY_URL=ws://127.0.0.1:9 \
xcodebuild test -project ios/HarborPhone.xcodeproj -scheme Harbor \
  -destination "platform=iOS Simulator,name=iPhone 17" -derivedDataPath ios/DerivedData -only-testing:HarborPhoneTests
```
- [ ] **Step 3:** Implement `SettingsHub`. `now` reads the row's current option from `SettingsCatalog` so the words match the inner page.
- [ ] **Step 4:** Run again. Expected: PASS.
- [ ] **Step 5:** Commit `feat(iphone): what the new Settings page holds`.

### Task 2: The first page

**Files:** Create `ios/Sources/HarborPhone/Pages/Settings/HubPage.swift`; Modify `Pages/Settings/SettingsPages.swift` (replace `RootPage`'s `groups`), `Base/SettingsList.swift` only if the card colour needs changing for inner pages

**Interfaces:** Consumes `SettingsHub`, `Face`, `Theme`, `p.navigationMark(size:)`, `BarGlassPicker`. Produces `struct HubPage: View`.

- [ ] **Step 1:** Build `HubPage`: a `ScrollView` on `Theme.canvas` with header (glow, face, name, `@username`, Switch profile pill), shortcut row, the update notice, titled tile groups, and on phones the `BarGlassPicker` on a `Theme.surface` card. Tiles and shortcuts are `NavigationLink(value: Stop.page(id))`; the face and name link to `Stop.profile(syncId)`.
- [ ] **Step 2:** Back button leading (calls `app.closeSettings()`), search button trailing. Search shows today's field and `Found` list.
- [ ] **Step 3:** Confirm inner pages already sit on `Theme.canvas` with `Theme.surface` rows; change only what doesn't.
- [ ] **Step 4:** Run the Task 1 command. Expected: PASS, including the words test in `SettingsTests`; add whatever translations it names.
- [ ] **Step 5:** Commit `feat(iphone): Settings opens with the profile, shortcuts and tiles`.

### Task 3: A page, not a sheet

**Files:** Modify `Pages/Settings/SettingsDoor.swift` (`SettingsLayer`, `SettingsSheet`)

- [ ] **Step 1: Add the test** for Review Focus 3 to `SettingsTests`: open Settings on a page, change profile, assert `door.path.isEmpty` and `SettingsWay.front(app) == nil`. Run; if it already passes, keep it as a guard.
- [ ] **Step 2:** Replace `.sheet` with an overlay that holds `SettingsSheet` when `front != nil`, with `.transition(.move(edge: .trailing))` (opacity under Reduce Motion). Keep `ShowsRecoveryKey`, `TvLayer` and `says` on it; call `door.forget(app)` once it has left; mark it `.isModal` for VoiceOver.
- [ ] **Step 3:** At the first page and the PIN pad, a drag from the leading edge follows the finger and closes past a third of the width or a fast flick. Deeper pages keep the system's back swipe.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** In the simulator, record opening and closing and check Review Focus 1, 2, 4 and 5 by screenshot.
- [ ] **Step 6:** Commit `feat(iphone): Settings is a page of its own`.

---

## Android

Commands from `android-tv/` with `JAVA_HOME=/opt/homebrew/opt/openjdk@17`. Paths below are under `android-tv/phone/src/`.

### Task 4: Hub model

**Files:** Create `main/java/app/harbor/phone/pages/settings/Hub.kt`; Test `test/java/app/harbor/phone/SettingsHubTest.kt`

**Interfaces:** Produces
```kotlin
data class HubGroup(val title: String, val ids: List<String>)
object SettingsHub {
    val shortcuts: List<String>
    fun groups(stremio: Boolean): List<HubGroup>
    fun wide(ids: List<String>): String?
    fun columns(widthDp: Int, bigText: Boolean): Int
    fun now(id: String, catalog: SettingsCatalog, facts: SettingsFacts, username: String?, version: String): String?
}
```
Android shows Storage and Data usage to everyone, as it does today.

- [ ] **Step 1:** Write the failing tests: Task 1's assertions in Kotlin (`groups(true)`, `groups(false)` giving `["harbor","sources","metadata"]`, the same `wide` and `columns` values), and the same `now` cases against the catalogue set up as in `SettingsRowsTest`.
- [ ] **Step 2:** `./gradlew -q :phone:testDebugUnitTest --tests app.harbor.phone.SettingsHubTest`. Expected: FAIL, unresolved `SettingsHub`.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run again. Expected: PASS.
- [ ] **Step 5:** Commit `feat(android): what the new Settings page holds`.

### Task 5: The first page

**Files:** Create `.../pages/settings/HubPage.kt`; Modify `.../pages/settings/SettingsSheet.kt` (`RootPage`), `.../pages/settings/SettingsParts.kt` (`SetPage` header)

- [ ] **Step 1:** `HubPage(catalog, app)`: same order as the iPhone, with `UpdateLine()` and `ReminderLines()` under the shortcuts and no bottom-bar control. Pushes go through `LocalSettingsNav`.
- [ ] **Step 2:** Back button and search button; search keeps `SetSearch` and `Found`. The root button of `SetPage` becomes `chevron.backward`, not `xmark`.
- [ ] **Step 3:** `./gradlew -q :phone:testDebugUnitTest :phone:assembleDebug`. Expected: PASS; add the translations any words test names.
- [ ] **Step 4:** Commit `feat(android): Settings opens with the profile, shortcuts and tiles`.

### Task 6: A page, not a sheet

**Files:** Modify `.../pages/MainTabs.kt`; Create `.../pages/settings/SettingsCover.kt`; Test `test/java/app/harbor/phone/WayTest.kt`

- [ ] **Step 1:** Add a guard test: `way.settings = SettingsOpening(); way.startOver()` leaves `settings == null`; `way.back()` with Settings open closes only Settings.
- [ ] **Step 2:** `SettingsCover(opening: SettingsOpening?)` replaces `HarborSheet(way.settings, …)`, at the same place in the layer order: slides in from the end side (mirrored right-to-left), black, inset from the system bars, taps don't pass through. It keeps the last opening while sliding out, and provides what `HarborSheet` gave its content that pages rely on (notices, questions).
- [ ] **Step 3:** `./gradlew -q :phone:testDebugUnitTest :phone:assembleDebug`. Expected: PASS, no new warnings.
- [ ] **Step 4:** On the emulator, check opening, the system Back at each depth, and Review Focus 1, 2, 4 and 5 by screenshot. Close the emulator after.
- [ ] **Step 5:** Commit `feat(android): Settings is a page of its own`.

Run the iPhone simulator and the Android emulator one at a time, never together.
