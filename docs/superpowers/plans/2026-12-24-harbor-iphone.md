# Harbor for iPhone Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A native iPhone app for Harbor, as finished as the Mac app, that someone who knows Apple's apps never has to learn.

**Architecture:** The phone runs the Mac's `AppModel` and page models by symlink (`ios/shared.txt`). `ios/Sources/HarborPhone` adds `Base` (system pieces), `Look` (cards, hero, buttons) and `Pages`. Each task owns its page folders and replaces placeholder views whose names and inputs are already fixed, so tasks can run side by side in clones of their own.

**Tech Stack:** Swift 6, SwiftUI (iOS 26+), Swift Testing, libmpv through MPVKit 1.1.1, AVKit for the small window.

**Spec:** `docs/superpowers/specs/2026-12-24-harbor-iphone-design.md`. It is the authority; the page descriptions there are requirements.

## Global Constraints

- iOS 26.0 and later; built with Xcode 27. No new third-party packages. MPVKit's LGPL product only; no GPL code from other players.
- System components for what the system does (`TabView`, `NavigationStack`, sheets with detents, `Menu`, `contextMenu`, `searchable`, `swipeActions`, `ShareLink`, `refreshable`). Glass only from the system and only on controls above content.
- Black page, white ink, no accent colour, no borders, no shine, no green ticks: "Watched" in words.
- System text styles only (Dynamic Type). No target under 44 points. A name is said once.
- Cards open with the zoom transition (`growsPage`, `Way.open(_:from:)`) and close back into the card. Reduce Motion gives a fade. Nothing appears without a transition.
- Words: the released app's, through `tr("…")`. A new one goes into `macos/Harbor/Strings/own.json` in all 15 languages, then `scripts/native-strings.mjs` must report no missing translation. Never "this Mac" on the phone. Nothing says Beta.
- Leading/trailing, never left/right: Arabic is mirrored (the player isn't).
- Every rule for all profile kinds: primary, own Stremio login, sharing one, none, child.
- Play picks as the profile's settings say; Sources shows the list; Continue Watching resumes.
- Live TV, Sports, watch parties, casting, home servers, plugins, statistics: no way in from the phone.
- The Mac's behaviour and tests don't change. Mac files are only split, never rewritten; a file shared with the phone never imports AppKit.
- No secrets, no user data, no real accounts; only the local stand-ins.

## Review Focus

- An account with no Stremio, no addons and no history: each page has a designed empty state with one way on, never a blank page.
- No internet at start and in the middle: saved pages stay, the reason and Try again are shown, downloads still play.
- The largest accessibility text size on the narrowest phone (375 pt): buttons wrap or stack, nothing is cut or overlaps.
- A child's profile reaching a title from outside its age by link, search, person page or "more like this": not opened.
- The app sent to the background, a call, headphones pulled, the screen locked, or iOS ending the app while a film plays: the place is kept, and coming back doesn't load again when the app is still alive.

---

### Task 1: Base

**Files:** `ios/Sources/HarborPhone/{Base,Look}/*`, `Pages/{MainTabs,PhoneRoot,Soon}.swift`, `Pages/Home/HomePage.swift`, `Pages/Start/*`, `ios/Tests/HarborPhoneTests/WayTests.swift`, `ios/HarborPhone.xcodeproj`

**Interfaces — produces (used by every task):**
- `Way.shared`: `tab: PhoneTab`, `steps: [PhoneTab: [Step]]`, `settings: SettingsOpening?`, `open(_ title: TitleRef, from: String?)`, `open(_ page: Page, from: String?)`, `open(_ place: Place, from: String?)`, `back()`
- `Theme` (canvas, surface, elevated, ink, inkMuted, inkSubtle, danger; inset 20, gap 12, rows 32, card 14, poster 12), `Motion` (open, close, quick, press, screen, `pick(_:reduce:)`)
- `Art(url:or:side:keeps:without:)`, `TitleMark(_:logo:width:height:font:side:)`, `Banner(url:height:stretches:words:)`, `HeroPager(titles:height:live:)`, `HeroFacts(title:)`, `Face(profile:size:)`
- `Shelf(_:note:items:gap:more:card:)`, `ShelfHead`, `ShelfWaiting(title:card:)`, `CardSize.poster/wide/across(_ page: CGFloat)`, env `pageWidth`, `zoom`
- `PosterCard(title:row:width:)`, `RankedCard`, `ContinueCard`, `TitleMenu(title:plays:)`, `.growsPage(_:_:)`, `MainButton`, `RoundButton`, `.buttonStyle(.sinks)`, `Nothing(symbol:title:text:action:go:)`, `.says(app)`, `.asks(…)`
- Routing in `StepPage`: every page a task builds already has its placeholder with the final name and inputs.

- [x] Tabs, ways, look, cards, hero, Home's first form, sign-in, picker; one model per run (`Running`)
- [x] Tests: each tab keeps its way; pages the model opens land on the open tab; places find their tab; a row shows part of the next card at 320–440 pt
- [ ] Looked at in English and Arabic; build on the owner's phone

### Task 2: Home and Discover

**Files:** own `Pages/Home/`, `Pages/Discover/` (`DiscoverPage`, `FeedPage(place:)`, `CataloguesPage`, `CuratedPage(name:)`, `AwardPage(award:)`, `BrandsPage(kind:)`, `ServicePage(service:)`, `FolderPage(row:folder:list:)`) and `Pages/Lists/GridPage.swift` (`GridPage(list:)`); may extend `Look/{Hero,Shelf,Cards}.swift`. Test: `HomeTests.swift`, `DiscoverTests.swift`.

**Interfaces — consumes:** Task 1; shared `HomeModels`, `HomeArranging` (`app.homeArrangement`), `LaterHomeRows`, `SourceRows`, `TrackerRows`, `DiscoverModel`, `FeedModel`, `GridModel`, `ServiceModel`, `AiDesk`. **Produces:** `FilterSheet` and `FilterState` (genre, year, service, sort) in `GridPage`, which Tasks 3 and 5 open with `Page.list`.

- [ ] Tests first: Home's order and hidden rows come from the profile's settings, for a child and for a profile without Stremio; an empty row isn't shown; a filter changed twice asks once for the last; the hero doesn't turn while touched, covered or under Reduce Motion
- [ ] Hero: textless portrait artwork from TMDB where there is one (the backdrop otherwise), about two thirds of the page, swiped by hand; the logo is not repeated in the picture
- [ ] Home whole: Continue Watching, Top 10, New Episodes and the rest of the Mac's rows in the profile's order; a row's title opens all of it; a child's Home; empty, offline, failed
- [ ] Discover: large title; tiles Movies, Shows, Anime, Collections; services; rows by taste; awards, lists, people
- [ ] The pages behind them, with the filter in a sheet that shows its choice and can be cleared
- [ ] Looked at: narrow and wide phone, Arabic, largest text, Reduce Motion, child, no Stremio, no internet; scrolling Home top to bottom without a dropped frame in Release

### Task 3: Titles, people, lists and Sources

**Files:** own `Pages/Title/`, `Pages/Lists/` except `GridPage` (`PersonView(person:)`, `PeoplePage`, `SagaPage(saga:)`), `Pages/Sources/`. Test: `TitleTests.swift`, `SourcesTests.swift`.

**Interfaces — consumes:** Task 1; shared `TitleModel`, `EpisodesModel`, `EpisodeModel`, `EpisodeText`, `ReviewsModel`, `CommentsModel`, `LetterboxdModel`, `PersonModel`, `PeopleModel`, `SagasModel`, `SourceDesk`, `RightSource`, `PickerState`, `StreamBadgeRules`. **Produces:** `EpisodeRow(video:title:)` and `SourceList(request:onPick:)`, which the player's panels (Task 4) use later; until then Task 4 keeps to its own.

- [ ] Tests first: the main button's words and act for new, begun, finished, unreleased, next episode; two scores in the order IMDb, Rotten Tomatoes, then the others (anime three, with MyAnimeList); Sources' order and filter; Play with nothing to pick by itself opens the list; a child is kept from a title over its age
- [ ] Title page as the spec's text, in its order; Trailer in a sheet with sound; season by `Menu`; episodes as wide cards; long shows (1,000 episodes) scroll without a wait
- [ ] Episode page; person, people and saga pages
- [ ] Sources sheet: medium detent first, large by pulling; states for looking, none found, addon failed, debrid key missing
- [ ] Looked at as in Task 2, and: no artwork, no logo, very long name, unreleased, a film with one source and a show with 200

### Task 4: Player and the small window

**Files:** own `ios/Sources/PhonePlayer/`, `Pages/Player/`, `ios/App/Harbor/HarborPhoneApp.swift` (ways up), `Base/Later.swift`'s `PlayerModel` stand-in (removed), `ios/shared.txt`; splits in `macos/…/PlayerModel.swift` and `Player/*`. From branch `pip-spike`: `WindowPictures.swift`, `FilmWindow.swift`, `SoftwareFrames.swift`; `FilmPlayer.swift`'s logic goes into `PhonePlayer.swift`. Test: `PlayerTests.swift`.

**Interfaces — consumes:** `PlaybackRequest`, `app.playback`, `app.closePlayer()`, `PlayerState`; the Mac's `PlayerModel` (shared after the split), `SourceOpener`, `StartTracks`, `TrackKeeper`, `SkipDesk`, `EndDesk`, `NextAsk`, `PlayerSubtitles`, `SubtitleFinder`. **Produces:** `PlayerPage(request:)`; `FilmKeeper.shared`, which owns the running player so that it outlives its view while the window is up.

- [ ] Tests first: what leaving does (window opens / pause / sound only from the lock screen); closing the window pauses and keeps the place; coming back never sends `loadfile`; a call and pulled headphones pause, a finished call goes on; double taps add up (10, 20, 30); the place is saved on leaving, not only on closing
- [ ] `PlayerModel` shared: AppKit, casting, engine and full screen behind small functions the phone supplies; both Mac test modes stay green
- [ ] Picture: gpu-next, HDR where the screen has it, fill by pinching, both landscape ways, first frame before the controls leave
- [ ] Controls as the spec's text; panels for subtitles, sound, episodes, sources, speed; skip intro, Up Next; time bubble on the line; VoiceOver
- [ ] Small window: opens by itself on leaving and by its button; software drawing where the GPU is refused; back without loading; lock-screen controls with artwork, headphones
- [ ] Looked at: film, episode with next, anime with intro, live subtitles of three kinds, broken source, slow source, long names

### Task 5: Search and Library

**Files:** own `Pages/Search/`, `Pages/Library/` except `DownloadsPage`. Test: `SearchTests.swift`, `LibraryTests.swift`.

**Interfaces — consumes:** Tasks 1–3 (`FilterSheet`, `GridPage`); shared `SearchModel`, `SearchPane`, `BrowseSession`, `CalendarModel`, `CollectionDraft`, `CollectionWords`, `ListsModel`. **Produces:** `CountRow(symbol:title:count:go:)`, used by Settings.

- [ ] Tests first: one list from the model's groups (best match, films, shows, people, collections), live and sports never in it; scopes; recent searches kept per profile and forgotten; Library's counts; sort and filter; removing can be undone
- [ ] Search with the system field and scopes; before typing recent searches and genres; nothing found, offline
- [ ] Library list with counts, recently added grid, Watchlist, History, Collections with an editor (order by dragging, picture, name), Calendar by day with reminders
- [ ] Looked at as in Task 2

### Task 6: Downloads

**Files:** own `ios/Sources/HarborPhone/Downloads/`, `Pages/Library/DownloadsPage.swift`, the season sheet in `Pages/Title/SeasonDownloadSheet.swift`, `Base/Later.swift`'s `DownloadCenter` stand-in (removed); a split in `macos/…/Downloads/DownloadCenter.swift`. Test: `DownloadTests.swift`.

**Interfaces — consumes:** shared `DownloadCenter` (rules, list, states), `AutoDownloadDesk`, `SeasonDownload`. **Produces:** `protocol FetchesFiles { start, pause, resume, cancel, info, delete }` in HarborUI, with the engine behind it on the Mac and `PhoneFetcher` (background `URLSession`) on the phone.

- [ ] Tests first: a download goes on after the app was ended and is found again; paths follow the app's folder after an update; a changed address asks for a new one; too little space says so before it starts; nothing is in the backup; HLS and torrents without a debrid service are refused with the reason
- [ ] `PhoneFetcher`; the split; both Mac test modes stay green
- [ ] Page, buttons on titles and episodes, whole seasons, space, cellular choice; playing without internet with its place kept
- [ ] Looked at: none, running, paused, failed, full phone, child

### Task 7: Profiles, children, sign-in, Settings, addons, trackers

**Files:** own `Pages/Start/`, `Pages/Settings/`, `Base/SettingsList.swift`. Test: `SettingsTests.swift`, `ProfileTests.swift`.

**Interfaces — consumes:** shared `GateDesk`, `ProfileActions`, `ProfileChoices`, `SettingsCenter`, `SettingsRows`, `SettingsActions`, `AddonDesk`, `AddonsHere`, `SiteDesk`, `TrackerLists`, `DebridAccounts`, `CatalogueDesk`.

- [ ] Tests first: every row shown does something on a phone and writes the same key as the Mac; a child sees no Settings but the way out; PIN waits after wrong tries; Face ID only after the PIN was typed once on this phone and gone when the PIN changes; signing out hides everything
- [ ] Sign-in whole: recovery key, code, new password, upgrade, account elsewhere; personal words for "this phone"
- [ ] Picker, new profile, editing, pictures, colours; PIN pad; Face ID; children's profile and its parent gate
- [ ] Settings sheet: grouped list, search in it, each page of the spec; addons with order by dragging and adding by address; trackers by code or web sign-in
- [ ] Looked at for every profile kind, Arabic, largest text

### Task 8: Finish

**Files:** any phone file; `macos/Harbor/Strings/own.json`. Test: `FinishTests.swift`.

- [ ] A test that no word shown on the phone says "Mac", "window", "click", "menu bar" or "Beta" in any language
- [ ] Every page once more: 375 and 440 pt, English and Arabic, default and largest text, Reduce Motion, VoiceOver order, empty, offline, child; placeholders and `SoonPage` gone
- [ ] Speed on the owner's iPhone in Release: Home without dropped frames, first picture under 1 s warm, back in the film within 0.3 s
- [ ] Icon, launch screen, version; both Mac test modes; build on the owner's phone
- [ ] A fresh reviewer reads the whole branch against the spec
