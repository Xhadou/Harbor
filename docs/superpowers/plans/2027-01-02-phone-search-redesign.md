# Phone Search Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Native execution, one fresh reviewer at the end.

**Spec:** docs/superpowers/specs/2027-01-02-phone-search-redesign-design.md

**Goal:** The Search tab and the search inside Settings on iPhone and Android phone as the spec draws them, released as 1.5.0.

## Global Constraints

- New words go through `tr`/`trKey` and need a translation in every language the app has.
- Reduced motion fades instead of moving; at large text nothing is cut (`SettingsHub.stacks` / `bigText`).
- Never commit the other session's `android-tv/app/**` changes.

## Review Focus

- A locked tab's titles must not appear in Trending.
- A child's profile, or no TMDB key, must show no trending row and no empty heading.
- Switching profile must not show another profile's recent searches or changes.
- Settings pages the profile may not see must not appear under "Recently changed".
- Offline: the page keeps recent searches and tiles, with no spinner that never ends.

## Tasks

1. **iPhone logic (test first).** `SearchTrending.mix(movies:shows:scope:locked:) -> [TitleRef]`: interleaved, movie first, no repeats, at most 10, locked places out, `.movies`/`.shows` give one kind only. `RecentChanges(store:profile:)`: `record(ids)`, `ids`, newest first, unique, at most 5. `SettingsChips.offered(words:finds:) -> [String]`: only words for which `finds` is true.
2. **iPhone Search page.** `SearchPage.swift`, `SearchStart.swift`: own title and pill field (keeps `way.wantsKeys`, submit remembers), pills, wrapping recent chips, ranked trending row, Browse tiles. Glow as on the Settings hub.
3. **iPhone Settings search.** `SettingsPages.swift`: chips and "Recently changed" while the query is empty. `Extras.settingsChanged` records the keys the user changed (those in `center.waiting`).
4. **Android logic (test first).** The same three in Kotlin, same rules and test cases.
5. **Android Search page.** `SearchPage.kt`, `SearchStart.kt`, `SearchDesk.kt` (+ `trending`).
6. **Android Settings search.** `SettingsSheet.kt`; `PhoneSettings.change` reports its keys.
7. **Finish.** Translations, whole test suites, look at every new state on simulator and emulator, review, versions 1.5.0 (Android code 10), tags `ios-v1.5.0`, `android-v1.5.0` with `--latest=false`, install on the iPhone.
