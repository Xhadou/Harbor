# Harbor for Android Phones Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An Android phone app that looks like the iPhone app 1.0.1, does what it does and gives the same answers, sharing the TV app's code.

**Architecture:** `android-tv/` stays the Gradle root. `:app` stays the TV app. `:shared` takes the TV's non-UI code (package `app.harbor.tv`, unchanged) and the rules the TV lacks (package `app.harbor.core.*`, carried over from HarborKit under the same type names). `:phone` (package `app.harbor.phone`) holds `base`, `look` and `pages`, mirroring `ios/Sources/HarborPhone`. Rules come first and are tested without a device; pages stand on them.

**Tech Stack:** Kotlin, Compose, Media3 1.8.0 with `org.jellyfin.media3:media3-ffmpeg-decoder:1.8.0+1` and `io.github.peerless2012:ass-media:0.5.1` in `:phone`; Haze (`haze`, `haze-glass`) for glass; Coil, OkHttp, kotlinx.serialization as on the TV; WorkManager; `androidx.biometric`; JUnit 4.

**Spec:** `docs/superpowers/specs/2026-12-30-harbor-android-phone-design.md`. It is the authority. What each page holds: `2026-12-24-harbor-iphone-design.md` and the released code in `ios/Sources/HarborPhone`.

## Global Constraints

- minSdk 28; `:phone` targets and compiles against the newest stable Android SDK installed by `sdkmanager`. `:app` keeps targetSdk 34 and its library versions.
- `applicationId "app.harbor.phone"`, label "Harbor", version 1.0.0 (versionCode 1), tags `android-v<x.y.z>`, file `harbor-android-v<x.y.z>.apk`. No release, tag or push without the owner.
- iPhone measures number for number, points as dp: canvas black, surface 0.11, elevated 0.16, muted ink .64, subtle ink .42, danger #FF6961; inset 20, gap 12, rows 32, card radius 14, poster radius 12.
- No accent colour, borders, shine or green ticks; "Watched" in words. Glass only on controls above content. Nothing says Beta. Never "this TV", "this Mac" or "iPhone" on the phone.
- Inter and rounded Material symbols. No Apple font, symbol or artwork is copied.
- No target under 48 dp. Start/end, never left/right; the player is not mirrored.
- Every word through `tr("…")` with the Mac's keys. A new one goes into `macos/Harbor/Strings/own.json` in all 15 languages, and `node scripts/native-strings.mjs --check` passes.
- Every rule for all profile kinds: primary, own Stremio login, sharing one, none, child.
- Settings documents: fields we don't know are written back unchanged.
- Live TV, Sports, watching together, casting, home servers, plugins, statistics, friends, Auto Sync, a torrent engine: no way in, and nothing of them sent.
- Only local stand-ins for services in tests and on emulators. No real account, no secret in the repo, a log or a report.
- A change in `:shared` runs `:shared` and `:app` tests. Commits end with the Co-Authored-By line.
- Carried-over rules keep the Swift type and function names, so both can be read side by side. No code from other players.

## Review Focus

- An account with no Stremio, no addons and no history: each page has an empty state with one way on, never a blank page.
- Android ending the app while a film plays or a download runs, and opening it again from Recents: place kept, download goes on, a PIN profile is asked for its PIN.
- No internet at start and halfway: saved pages stay, the reason and Try again show, downloads play.
- A child's profile reaching a title over its age by link, search, person page, notification or "more like this": not opened.
- Font size 200 % and display size largest on a 360 dp phone: buttons wrap or stack, nothing is cut or overlaps.

## How the work runs

- Order: 1 with 3, 4 and 5 beside it (new packages in an empty `:shared`), then 2, 6 and 7, then 8–11, then 12–17, then 18. A task may begin once those it consumes are merged.
- Each helper works in its own worktree and branch from `android-phone`; the lead merges, then runs all three modules' tests.
- Builds go through one queue with two places: this computer has 16 GB.
- Commands, from `android-tv/` with `JAVA_HOME=/opt/homebrew/opt/openjdk@17`: `./gradlew -q :shared:testReleaseUnitTest :app:testReleaseUnitTest :phone:testDebugUnitTest`; `./gradlew -q :app:assembleRelease :phone:assembleDebug`.

---

### Task 1: The shared module

**Files:** Create `android-tv/shared/{build.gradle.kts,consumer-rules.pro,src/…}`. Modify `android-tv/{settings,build}.gradle.kts`, `app/build.gradle.kts`, `app/proguard-rules.pro`. Move the 50 non-UI files and their tests, `test/resources` and `assets/{avatars,kids}` to `shared`. Split `Menu, PlayerPanel, Settings, SettingsLanguages, PhoneInput, Search, Trailer, Ui, PlayNext, Updates, AppModel`: declarations without UI move to `shared` files of their own.

**Interfaces — produces:**

- `interface AppHost { val appName: String; val deviceName: String; val thisDevice: String; val releases: ReleaseChannel?; val hasIntro: Boolean; fun publishContinue(items: List<LibItem>); val storage: SecretStore }`, `data class ReleaseChannel(val tag: Regex, val asset: Regex, val filePrefix: String, val installAction: String)`
- `class AppModel(app: Application, val host: AppHost)`, made by a `ViewModelProvider.Factory`; `TvHost` in `:app` gives today's exact values ("Harbor TV", "Android TV", "this TV").
- `interface SecretStore { fun preferences(app: Application): SharedPreferences }`; the TV's returns `getSharedPreferences("harbor", 0)`.
- `AppModel.showStack(screens: List<Screen>)`: puts another history in use and restores `meta`, `streams` and `extras` of its top screen from `pages`, as `back()` does.
- `AppModel.introShowing` starts as `host.hasIntro` (true on the TV): Home never refreshes while it is true.

- [ ] **Step 1:** Record the baseline: all TV tests' count and result, size and `aapt2 dump badging` of `:app:assembleRelease`, `sidebar` instrumented test on an emulator.
- [ ] **Step 2:** Raise Kotlin (and AGP and Gradle as it requires) for the whole root to the version Haze's current release needs; the TV's libraries stay. All TV tests pass. Commit on its own.
- [ ] **Step 3:** Splits inside `:app`. Tests pass, no text or value changed. Commit.
- [ ] **Step 4:** `AppHost` with the TV's values. Test `TvHostTest`: device name is exactly `"Android TV"`, app name `"Harbor TV"`, tag regex matches `tv-v0.11.0` and not `android-v1.0.0`, `ios-v1.0.1`, `v1.1.0`. Commit.
- [ ] **Step 5:** `:shared` with `namespace "app.harbor.shared"`, the Compose compiler plugin on, `MAL_CLIENT_ID` in its BuildConfig; files and tests moved with `git mv`. `VaultCryptoTest` and `HandoverTest` must run, not skip: they find `../../src` and `../../service` from `shared/`.
- [ ] **Step 6:** Test `StacksTest`: two histories swapped by `showStack`; the open title's `meta` is the right one after each swap; `back()` in one leaves the other alone.
- [ ] **Step 7:** `python3 scripts/tv-source.py` still works; the licence list of the TV is the same as in Step 1. Release build over the published 0.11.0 on an emulator keeps its data. Commit.

### Task 2: The iPhone's rules for both

**Files:** `shared`: `Skip.kt`, `Kids.kt`, `ContinueRule.kt`, `ProfileSettings.kt`, `Updates.kt`, `AppModel.kt`; `src/lib/updater/github-releases.ts`, `macos/…/Update/UpdateFeed.swift`. Swift sources: `HarborKit/Watching/{Skip*,Continue*,WatchedElsewhere}.swift`, `HarborKit/Home/Kids.swift`, `HarborKit/Settings/{DeviceSettings,SettingsWriter}.swift`, `HarborUI/ContinueRules.swift`.

- [ ] Skip times by the weight behind them (`483b862ce`, `d7f32025f`), against `Fixtures/skip-answers.json`
- [ ] Daily limit: `CurfewRecord` remembers ten days. Test: 60 minutes used on the 30th, date set to the 29th and back: still 60; an unlock ends when the date changes; an old stored record is read
- [ ] Continue Watching follows `cwSources, cwHideCaughtUp, animeCwEnd, cwPlayUnreleased, cwPreferEpisodeStill, cwPerProfile, cwClearProviderProgress, animeOnlyInAnimeRoom`; the Swift tests' cases carried over
- [ ] A setting changed on "Shared" reaches every profile in `settingsSharers(profiles, id)`; an Independent one is left alone; one write failing is tried again for that profile only
- [ ] A PublicMetaDB sign-in and unknown vault and settings fields survive every TV write (test each writer with a document holding `"future": {"a": 1}`)
- [ ] Release lists read 100, in the TV, React and Swift checks; each one's own tests run
- [ ] All `:shared` and `:app` tests

### Task 3: Words and data

**Files:** `shared/src/main/java/app/harbor/core/base/Words.kt`, `core/data/Lists.kt`; Gradle copy tasks in `shared/build.gradle.kts`; `scripts/native-strings.mjs`.

**Produces:** `fun tr(key: String, vararg values: Pair<String, Any>): String`, `fun trKey(key: String): String?`, `object Words { var language: String; val rightToLeft: Boolean }`; `trCount(key, n, …)` as in `Words.swift`; bundled `lists.json`, curated, awards, film-registry and brand-index data as typed readers.

- [ ] Against `Fixtures/words.json`: plurals of Arabic, Polish and Russian, placeholders, fallback to English
- [ ] `own.json` is not in the APK; the scan covers `.kt` in `phone/` and `shared/`; `--check` fails on a made-up key (tried once by hand)
- [ ] Shared texts a person reads (errors, notices) go through `tr` with English unchanged on the TV

### Task 4: Sources

**Files:** `shared/src/main/java/app/harbor/core/{streams,picker}/`, from `HarborKit/{Streams,Picker}` without `JSRegex*`, `JSCase*`, `JSUnicode*`; Java regex takes their place.

**Produces:** `StreamParser`, `StreamScoring`, `StreamTrust`, `StreamPipeline.run(PipelineInput): PipelineResult`, `SourceShelf`, `SourceTable`, `AutoChoice`, `SourcePick`, `DeadSources`, `SourceQuestion`, `StreamChoices` (from the profile's settings), `PlayableHere.check(stream): Playable` (what this phone's decoders manage: codec, bit depth, size).

- [ ] Fixtures: every `streams-*.json`, `picker-*.json`, `auto-choice.json`, `source-question.json`. A case may be left out only when it tests the JS regex engine itself, and is named in the report
- [ ] Patterns whose meaning differs in Java (`\b`, `\w`, `\s`, case folding outside ASCII, look-behind) are listed and tested with Cyrillic, Arabic and Japanese names
- [ ] The same fixtures pass as an instrumented test on an emulator: Android's regular expressions are ICU's, not the JVM's (`\w`, `\b` and case differ), so a green unit test alone proves nothing
- [ ] `PlayableHere`: 10-bit H.264 is not playable without a decoder for it; the order of the list is unchanged; Play takes the first playable
- [ ] 1,500 sources read and ordered in under 400 ms on this Mac's JVM, off the main thread

### Task 5: Debrid

**Files:** `shared/…/core/debrid/`, from `HarborKit/Debrid` and `HarborUI`'s `DebridCenter`, `PastedLink`, `TorrentFiles`.

**Produces:** `interface DebridService { val slug: DebridSlug; suspend fun account(): DebridAccount; suspend fun cached(hashes: List<String>): Set<String>; suspend fun link(entry…): DebridLink }` with the Swift protocol's members, for Real-Debrid, TorBox, AllDebrid, Premiumize, Debrid-Link; `DebridDesk`, `SourceServices`, `SourceRoute`.

- [ ] The Swift tests' requests and answers carried over for all five, with a local server; `debrid-library.json`
- [ ] The right episode's file out of a season pack; a wrong key, a used-up account and a busy service each say so in words; no key or link in a log
- [ ] Keys come from the vault's sealed settings (`rdKey tbKey adKey pmKey dlKey`), written back sealed

### Task 6: Rows, lists and titles

**Files:** `shared/…/core/{home,browse,titles,library}/`, from `HarborKit/{Home,Browse,Titles,Cards}` and the matching models in `ios/Sources/HarborPhone/Shared`; not sports, live TV, groups.

**Produces:** `HomeArrangement`, `RowsLoader`, `CuratedHome`, `HeroPlaces`, `FeedRows(place)`, `TitleGrid` with `GridFilter(genre, year, service, sort)`, `StreamingServices`, `Awards`, `MyCollections`, `CalendarDays`, `EpisodeBook`, `EpisodeOrders`, `PersonWork`, `SearchGroups`, `KidsGate`.

- [ ] Fixtures `taste, episodes, anime-entries, title-background, tracker-shelves, content-advisory, library-repair`; the Swift tests' cases for the rest
- [ ] Home's order, hidden and renamed rows from the `home` and `anime` documents; a child's rows by age; without a TMDB key; without Stremio
- [ ] Answers are kept on disk and shown first, then renewed; a failed row keeps what it showed
- [ ] `KidsGate` refuses a title over the age wherever it comes from

### Task 7: The phone's base

**Files:** `android-tv/phone/`: `build.gradle.kts`, manifest, `base/{PhoneApp,PhoneHost,Way,Secrets,Standins}.kt`, `look/{Theme,Motion,Type,Symbols,Glass,Art,Buttons,Cards,Shelf,Hero,Face,States,Sheet,HoldMenu,TitleRow}.kt`, `pages/{PhoneRoot,MainTabs,Bar,StepPage}.kt`, `pages/start/{SignInPage,WhoPage,PinPad}.kt`.

**Consumes:** Task 1. **Produces:**

- `Way`: `tab: PhoneTab`, `steps: Map<PhoneTab, List<Step>>`, `press(tab)`, `open(step, from: String?)`, `back(): Boolean`, `settings: SettingsOpening?`; each tab's history goes to the model by `showStack`
- `Theme`, `Motion.{open .42, close .38, sources .34, film .36, screen .5, quick .26, press .22}` as springs without overshoot; `Motion.pick(spec, reduced)`
- `Modifier.glass(shape, tint)`: Haze glass from API 33, blur from 31, fill below
- `PosterCard, WideCard, RankedCard, ContinueCard, NameTile`, `Shelf`, `CardSize.poster/wide/continues(page)`, `HeroPager`, `Art`, `TitleMark`, `MainButton`, `RoundButton`, `Nothing(symbol, title, text, action)`, `HarborSheet(detents)`, `HoldMenu(items)`, `Modifier.growsPage(key)`
- `StepPage`: a placeholder for every page of tasks 8–16 with its final name and inputs, those of `MainTabs.swift`
- Debug builds take service addresses from an intent (`Standins`); a release build has no such code

- [ ] Tests: each tab keeps its history; a second press goes to the first page, then to the top; back closes sheet, page, tab, app in that order; card sizes at 320–440 dp equal `Shelf.swift`'s formulas; the bar shrinks after 64 dp down and returns after 24 dp up
- [ ] Tests: sign-ins are encrypted by a Keystore key; `allowBackup` is false and the extraction rules empty; a lost key signs out cleanly instead of crashing
- [ ] Cards grow into pages and follow the back gesture (`PredictiveBackHandler`); animations off gives a 200 ms fade
- [ ] Sign-in (also new account, recovery key, code), Who's watching, PIN pad, first Home from today's shared rows
- [ ] Beside the iPhone simulator at the same width: Home, a title's opening, Who's watching, sign-in. API 28, 31, 33 and newest

### Task 8: Home and Discover

**Files:** `phone/pages/{home,discover}/`, `pages/lists/{GridPage,FilterSheet}.kt`. **Consumes:** 3, 6, 7. **Reference:** `Pages/{Home,Discover}`, `Lists/GridPage.swift`.

- [ ] Tests: order and hidden rows from the settings; an empty row isn't shown; a filter changed twice asks once; the hero rests while touched, covered or with animations off, and turns after 8 s
- [ ] Hero with half-speed picture; every row of the iPhone; a child's Home; empty, offline, failed; pull to refresh
- [ ] Discover with its tiles and all pages behind them
- [ ] Looked at beside the iPhone; Home scrolled top to bottom in a release build with `dumpsys gfxinfo` recorded

### Task 9: Titles, people and Sources

**Files:** `phone/pages/{title,sources}/`, `pages/lists/{PersonPage,PeoplePage,SagaPage}.kt`. **Consumes:** 4–7. **Produces:** `EpisodeRow`, `SourceList(request, onPick)`.

- [ ] Tests: the main button for new, begun, finished, unreleased, next episode; scores in the iPhone's order; watched for a season, up to here, all released (one write each); spoilers hidden as set; Play opens the list when nothing is picked by itself
- [ ] All parts of `Pages/Title`: episodes, episode page, orders, cast, series, more like this, details, More, share, art
- [ ] Sources sheet: half height first; filter; looking, none, addon failed, key missing, "Can't play on this phone"; pasted links
- [ ] Looked at: no artwork, no logo, very long name, 1,000 episodes, 200 sources

### Task 10: Player

**Files:** `phone/player/{FilmService,FilmPlayer,Renderers,Styled,Window}.kt`, `phone/pages/player/`. **Consumes:** 1, 2, 4, 7. **Produces:** `FilmKeeper` (the running film, outliving its page), `PlayerPage(request)`.

- [ ] Tests: place saved on leaving, pausing and every 30 s; a source that fails gives way to the next, three times; double taps add up 10, 20, 30; hold gives 2×; a call and pulled headphones pause, a finished call goes on; an ended app keeps the place; the next episode keeps to the release
- [ ] `MediaSessionService`: lock screen, headphones, notification with artwork; picture-in-picture by itself on leaving, its buttons, closing it pauses, returning loads nothing
- [ ] Instrumented: the six sound clips of `PlayerAudioTest`; ASS with fonts from the file, SRT, PGS
- [ ] Controls, panels, gestures, timeline pictures, Skip, Up Next, end page, still watching, sleep, resume question as in `Pages/Player`; HDR on `SurfaceView`
- [ ] Looked at: film, episode, anime, broken source, slow source, long names, cut-out screens

### Task 11: Search and Library

**Files:** `phone/pages/{search,library}/`, `phone/base/Reminders.kt`. **Consumes:** 6–9.

- [ ] Tests: groups in the iPhone's order without live and sports; recent searches per profile; sort and filter; removing can be undone; reminders are planned up to 48 ahead, again after a restart, and none for a locked or child profile
- [ ] Search page with genre tiles, kinds, scopes, link card; Library with counts, Watchlist, History, Collections and editor, Calendar; notification permission asked with the first reminder

### Task 12: Downloads

**Files:** `shared/…/core/downloads/` from `HarborKit/Downloads`, `phone/downloads/{DownloadWorker,DownloadCenter}.kt`, `pages/library/DownloadsPage.kt`, `pages/title/SeasonDownloadSheet.kt`. **Consumes:** 4, 5, 9, 10.

- [ ] Tests: goes on after the app is ended and the phone restarted; an expired link is asked for again; 500 MB stay free; three per host; mobile data only when allowed; HLS and DASH refused with the reason; each profile sees its own; none for a child
- [ ] A long download as a user-started job (API 34) or foreground service (below); notification with pause and cancel; page, buttons, whole seasons; playing without internet with its place

### Task 13: Trailers

**Files:** `phone/pages/trailers/`. **Consumes:** the shared `Trailers`, 7–9. **Reference:** `Pages/Trailers`.

- [ ] Tests: by themselves only on Wi-Fi, silent, not for a child or in battery saver; given up after the iPhone's times; a pressed one wins; gone when its page is
- [ ] In the hero, on title pages and full with sound; both choices in Settings

### Task 14: Online subtitles

**Files:** `shared/…/core/subtitles/` from `HarborKit/Subtitles` without `Sync/`; `phone/pages/player/SubtitlePanel.kt`. **Consumes:** 10.

- [ ] Fixtures `subtitles-words, subtitles-choice, subtitles-sources`; archives and encodings of the Swift tests
- [ ] OpenSubtitles, SubDL, SubSource, Wyzie with keys from the vault; second language; look settings; shift by 0.1 s; lines move above the controls

### Task 15: Trackers and talk

**Files:** `shared/…/core/tracking/` from `HarborKit/Account/{PublicMetaDb,Letterboxd}`, `Titles/TitleTracking.swift`, `TrackerLists.swift`; `phone/pages/title/{TalkSheets,TrackingMenu}.kt`, `pages/library/TrackerListPage.kt`. **Consumes:** 2, 6, 9.

- [ ] Tests from Swift: lists of all six; a waiting episode never moves a list backwards; refused sign-ins wait
- [ ] Sign-in by code or browser; comments and reviews with spoilers covered; watchlist brought over from Trakt

### Task 16: Profiles, children, settings, addons, account

**Files:** `phone/pages/{start,settings}/`, `phone/base/FingerDoor.kt`; `shared`: `ProfileEdit.kt`, `Vault.kt`, `Sessions.kt`. **Consumes:** 2–7.

- [ ] Tests: every row shown does something and writes the Mac's key; for every setting the document written equals the Mac's (`SettingsWriter` cases); fingerprint only after the PIN was typed once here, gone when the PIN changes; approving a device, new recovery key and new password against `vault-fixtures.json`
- [ ] All pages of the iPhone's settings; pictures for profiles; make primary; copy; parent PIN; locked tabs; sessions with ending others; addons with order, on/off, this device only, directory; language chosen inside the app; deletion of the account
- [ ] Children: own Home and search, daily limit, parent's PIN to leave

### Task 17: Updates, licences, release files

**Files:** `phone/base/Updates.kt`, `phone/build.gradle.kts`, `scripts/tv-source.py` (takes `--app phone`), `docs/android-phone.md`, `README.md`, `PRIVACY.md`, `TERMS.md`. **Consumes:** 1, 7.

- [ ] Tests: offers only `android-v…` with `harbor-android-…apk`; `setAppPackageName` refuses another app's file; notes in the card
- [ ] Release signing from `HARBOR_ANDROID_KEYSTORE*` in `~/.gradle/gradle.properties`; a build without it fails only for `:phone:assembleRelease`. The key is made once, with a backup folder in Downloads
- [ ] Licence page and source archive list every library of the phone; privacy and terms name the phone; an install guide for people

### Task 18: Finish

- [ ] A test that no word shown on the phone says Mac, iPhone, TV as this device, click, window or Beta, in any language
- [ ] Every page beside the iPhone: 360 and 430 dp, English and Arabic, font size 100 and 200 %, animations off, TalkBack order, empty, offline, child; placeholders gone
- [ ] Baseline profile; release build started, scrolled and played on emulators with API 28, 31, 33 and newest; app size noted
- [ ] TV: all tests, release build over 0.11.0; measured on the Hisense when the owner says so
- [ ] A fresh reviewer reads the branch against the spec; findings mended
- [ ] A build for the owner's S23 with a short list of what to try
