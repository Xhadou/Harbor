# Storage and Data usage Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement your task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Two pages, Storage and Data usage, on the Mac, iPhone, Android phone and Windows.

**Architecture:** The rules are written once in HarborKit (`Usage/UsageBook.swift`, `Usage/StorageRules.swift`) and carried over to Kotlin and TypeScript; all three answer `macos/Harbor/Tests/HarborKitTests/Fixtures/usage.json`. Each app has a meter that every way out of the app reports to, a desk that keeps the book, and two pages.

**Tech Stack:** Swift 6 and SwiftUI; Kotlin, Compose, Media3, OkHttp; React, TypeScript, Tauri 2, Rust.

**Spec:** `docs/superpowers/specs/2026-12-30-harbor-storage-data-usage-design.md`. It is the authority.

## Global Constraints

- Everything stays on the device: `usage.json` beside the app's other files, never in the account, a backup, a bug report, a log or a request.
- Totals are the device's. Titles are the open profile's only. A child's profile has neither page, nor a way to one.
- `profile` in a line is the profile's id as downloads and watching use it.
- Settings of this device, never synced: `storage.deleteWatched` (never, now, day, week; default never), `storage.downloadsLimitGb` (none), `usage.mobileLimitGb` (none), `usage.atLimit` (ask, smaller; default ask).
- Not counted: anything from this device itself (127.0.0.1, ::1, localhost, files) and from private addresses (10/8, 172.16/12, 192.168/16, 169.254/16, fc00::/7, fe80::/10, `.local`). Never twice: a film that comes through a local proxy or the torrent engine is counted where it enters the device.
- A redirect, a retry, a failed or a stopped request counts with what really came.
- Counting never blocks: no work on the player's or the network's own threads beyond adding to a number. The book is written every 30 s when changed, and when the app goes to the background or ends.
- A damaged `usage.json` starts a new book; it never stops the app.
- Kinds: `film` (watching, subtitles of it), `download`, `trailer`, `live`, `other` (pictures, lists, everything else). Shown as "Films and episodes", "Downloads", "Trailers", "Live TV", "Pictures and lists".
- Sizes through each app's own formatter, decimal gigabytes.
- Look: each app's own (no accent colour, borders or shine). The ring is the only place with several colours: calm shades, the same colour per part on every page. Every change animates; Reduce Motion fades. VoiceOver and TalkBack read the ring as one sentence.
- Every word through `tr("…")` / `t("…")`, the same English on all apps, in all 15 languages, put into `src/lib/i18n/locales`; the wording table is below. No "Beta".
- Only local stand-ins for services. No real account, no install on the owner's devices, nothing pushed or released.
- Commits end with `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`.

## Review Focus

1. Deleting what somebody still wants: another profile's download, one that plays, one from before `savedBy` was written. It must stay.
2. Counting twice or not at all: torrents and proxies on 127.0.0.1, a film that goes from Wi-Fi to mobile in the middle, a resumed download.
3. Titles of a profile with a PIN on another profile's page.
4. Switching "delete by itself" on with much already watched: nothing goes before the viewer said yes to a named amount.
5. The clock: a film over midnight, the last day of a month, a time zone that changes.

## Wording

Shared by all apps, besides words they have already (Downloads, Stream cache, Poster thumbnails, Temporary files, Watched, Clear, Reset, Cancel, Today):

"Data usage" · "Storage" · "{size} still free" · "Clear {size}" · "Lists and pages" · "Pictures" · "Settings are always kept" · "Downloads, biggest first" · "{n} watched" · "{n} episodes" · "Delete what I've watched" · "Delete {n} downloads, {size}?" · "Delete by itself after watching" · "Never" · "At once" · "After a day" · "After a week" · "Only downloads this profile saved go by themselves." · "{size} you have already watched goes now." · "Limit for all downloads" · "No limit" · "Automatic downloads wait: the limit for downloads is reached." · "This month" · "All time" · "Wi-Fi" · "Mobile data" · "Films and episodes" · "Trailers" · "Live TV" · "Pictures and lists" · "What used the most" · "{size} an hour" · "Counting since {date}" · "Nothing counted yet" · "{size} sent to other peers" · "Reset data usage?" · "All numbers start again from zero." · "Your home network and this device don't count." · "Mobile data limit" · "{size} a month" · "At the limit" · "Ask before playing" · "Pick smaller sources" · "You have used {used} of {limit} mobile data this month." · "Your mobile data limit is reached" · "Play anyway" · "Harbor picks smaller sources until next month."

## Tasks

### Task 1: Rules (done by the lead)

- [x] `UsageBook`, `MobileLimit`, `StorageRules`, `DeleteWatched`, `usage.json`, `UsageTests`.

### Task 2: Words and the torrent engine's count — branch `usage-base`

**Files:** `src/lib/i18n/locales/*`, `src-tauri/src/torrent_engine.rs`, `src-tauri/src/lib.rs` and `macos/HarborEngine` where commands are listed, `macos/Harbor/Sources/HarborEngine/TorrentEngine.swift`; tests beside them.

**Produces:** every word above in 15 languages; the command `torrent_engine_traffic() -> [{ infoHash, received, sent }]`, bytes since the program started, never going down when a torrent is paused, ends or is removed; in Swift `TorrentEngine.traffic() async throws -> [Traffic]` with `infoHash: String, received: Int64, sent: Int64`.

- [ ] Test first: two sessions on this machine, one gives the other a file; received and sent are at least the file's size, and stay after pause and removal.
- [ ] `node … scripts/check-i18n.mjs` and `cargo test` for the engine pass. Commit.

### Task 3: Mac — branch `usage-swift`

**Files:** create `HarborKit/Usage/Meter.swift`, `HarborUI/Usage/UsageDesk.swift`, `HarborUI/Usage/StorageDesk.swift`, `HarborUI/Settings/StoragePart.swift` (rework), `HarborUI/Settings/UsagePart.swift`, `HarborUI/Usage/UsageRing.swift`; modify the places that make a `URLSession`, `HarborPlayer`'s core, `DownloadCenter`, settings lists and search.

**Produces, for Task 4:**
```swift
public final class Meter: Sendable {                       // HarborKit
    public static let shared: Meter
    public func add(_ kind: UsageBook.Kind, received: Int64, sent: Int64 = 0, mobile: Bool, for what: Use? = nil)
    public func take() -> [(use: UsageBook.Line, named: UsageBook.Title?)]
    public static func counts(_ url: URL?) -> Bool          // false for this device and private addresses
}
public final class CountedSession: NSObject, URLSessionTaskDelegate // didFinishCollecting metrics → Meter, by kind
@MainActor @Observable final class UsageDesk { var book: UsageBook; func sum(_:) ; func titles(_:); func reset(); var limit: MobileLimit; func flush() }
@MainActor @Observable final class StorageDesk { struct Part; var parts: [Part]; var titles: [SavedTitle]; var free: Int64; func measure() async; func clear(_ parts: Set<Part.ID>) async -> Bool; func deleteWatched() async; func sweep() async }
```
`UsageDesk` and `StorageDesk` are shared with the iPhone through `ios/shared.txt`.

- [ ] Meter: `URLSessionTaskMetrics` transactions that came from the network, body and header bytes both ways, `isCellular` per transaction. Test against a server on this machine that counts what it sends, with `counts` told to let it through: within 2%.
- [ ] Films: the core's `cache-speed` once a second while a file is open, times the seconds gone by. Test: a server on this machine, a film played through and one jumped in: within 5% of what the server sent. Trailers, Live TV and the timeline's pictures say their own kind.
- [ ] Torrents through `traffic()`, by title and by whether they are watched or saved. Downloads by what `received` grows by.
- [ ] `DownloadItem.savedBy` and `watchedAt`, written by `DownloadCenter`; old lists still read.
- [ ] Both pages, the limits, delete by hand and by itself. Switching it on names the amount first.
- [ ] The Mac's kids profile sees neither. Settings search finds both.
- [ ] Full `swift test`; pictures of both pages, light on data and full, in English and Arabic.

### Task 4: iPhone — branch `usage-swift`, after Task 3's interfaces are committed

**Files:** create `ios/Sources/HarborPhone/Pages/Settings/StoragePage.swift` and `UsagePage.swift`; modify `AboutPages.swift`, `SettingsPages.swift`, `PhoneFetcher.swift`, `PhonePlayer.swift`, `TrailerPlayer.swift`, `ios/shared.txt`.

- [ ] Downloads in the background count what came while the app was closed, once.
- [ ] Mobile limit: a notice at 80% and at the limit, each once a month (`toldNear`, `toldOver`). At the limit on mobile data: "ask" asks before playing; "smaller" lets the automatic choice take at most 720p, or the smallest there is. A source chosen by hand is played as chosen. Downloads that start by themselves wait for Wi-Fi.
- [ ] Phone tests; pictures of both pages in the simulator, in English and Arabic, with the largest text too.

### Task 5: Android phone — branch `usage-android`

**Files:** create `shared/…/core/usage/UsageBook.kt`, `StorageRules.kt`, `Meter.kt`; `phone/…/pages/settings/StoragePage.kt`, `UsagePage.kt`, `phone/…/usage/`; modify `Data.kt` (`Net.client`), `FilmPlayer.kt`, `OkHttpFetcher.kt`, `PhoneApp.kt`, `DownloadCenter.kt`, `AboutParts.kt`.

**Consumes:** the Swift rules, line for line, under the same names, and `usage.json`.

- [ ] Rules and fixture test (`UsageBookTest`).
- [ ] Counting as a network interceptor on every OkHttp client, wrapping the body so that bytes count as they are read, by network (`TRANSPORT_CELLULAR`). Test with MockWebServer: whole, cut off, redirected, gzip.
- [ ] Both pages, limits, mobile limit, as Task 4 says it. TV unchanged but for the shared code; its tests pass.
- [ ] On an emulator: what `TrafficStats.getUidRxBytes` says for a page of pictures and a film from the computer, against ours: within 5%.

### Task 6: Windows — branch `usage-react`

**Files:** create `src/lib/usage/book.ts`, `storage-rules.ts`, `meter.ts`, `src-tauri/src/usage.rs`; `src/views/settings/usage-panel.tsx`, `src/views/settings/storage/*`; modify `storage-panel.tsx`, `nav.tsx` and the lists beside it, `http_fetch.rs`, `stream_proxy.rs`, `download.rs`, `trailer.rs`, `mpv.rs`.

- [ ] Rules and fixture test (`tests/usage-book.test.ts`).
- [ ] Rust adds up by kind; `usage_take() -> [{ kind, received, sent }]` empties it, asked every 15 s. Films by `cache-speed`, torrents by `torrent_engine_traffic`, web requests in `http_fetch.rs`, the window's own by the browser's resource timing where it gives a size.
- [ ] What the window loads without giving a size is not guessed: the page says so in its foot.
- [ ] Both pages; no mobile limit, no Wi-Fi and mobile apart. Settings search, `check-settings*.mjs` and `check-i18n.mjs` pass.
- [ ] `cargo test` of what is new, the TypeScript suite in three parts, typecheck, lint and format; pictures of both pages.

### Task 7: Together (lead)

- [ ] Merge the branches, run every app's tests, a fresh reviewer over the whole, fix what is found. The owner is shown pictures and asked about a release.
