# Auto-skip accuracy Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Auto-skip lands where the segment ends, skips only timings that fit the file being played, and behaves the same on the Mac and the TV.

**Architecture:** Two independent tasks, one per platform, each changing the existing merge rules, the trust given to each source, the seek, and the caching. No new source, no redesign. The findings they implement are in the spec.

**Tech Stack:** Mac: TypeScript in `src/lib/skip-intro/`, `src/views/player/`; tests with the repo's runner in `tests/`. TV: Kotlin in `android-tv/app/src/main/java/app/harbor/tv/Skip.kt`, `Player.kt`, `Chapters.kt`; JUnit tests in `android-tv/app/src/test`.

**Spec:** `docs/superpowers/specs/2026-12-16-auto-skip-findings.md` (defects D1–D10 and the fix list).

## Global Constraints

- Mac checks: `pnpm run typecheck` (never `tsc -b`), `pnpm run check` for changed files, and the test runner for `tests/`.
- TV checks: from `android-tv/`, `export JAVA_HOME=/opt/homebrew/opt/openjdk@17 && ./gradlew -q :app:testReleaseUnitTest :app:assembleRelease`; a worktree needs `android-tv/local.properties` copied in.
- Field names and defaults stay the Mac's (`autoSkipIntro`, `autoSkipRecap`, `autoSkipOutro`, `showSkipButton`, `skipButtonHideSec`).
- No user-visible copy changes beyond what a fix needs; comments only for non-obvious decisions.
- Never push, never release. Commit on your own branch (TV) or leave uncommitted (Mac, main checkout).

## The rules both platforms end up with

1. **Merge order:** titled chapters from the file first, then AniSkip, SkipDB, TheIntroDB, IntroDB.app. One segment per kind (intro, recap, credits), from the highest-ranked source that has one; lower sources never add a second segment of a kind.
2. **Length veto:** when the file's length is known and SkipDB answers `out-of-range` for a kind, that kind is dropped from the sources that cannot check length (TheIntroDB, IntroDB.app). SkipDB's own `adjusted` timings are used as given.
3. **Credits may run to the end:** a credits segment whose end is the end of the file is kept however long it is; the 360 s cap applies to the others.
4. **Skips are exact:** a skip seeks to the segment end exactly (Mac: `seek(end, "exact")`; TV: already exact). A credits skip on the TV seeks to the credits end when it is more than 5 s before the file end, and goes to the next episode only when it is not.
5. **Skipped once:** a segment is auto-skipped once per playback, remembered by `kind:start:end`; a later source update does not re-arm it; seeking back into it shows the button only.
6. **Failures are not cached:** an empty result caused by a failure is not cached; a source that failed is asked again next time. Cooldowns are per title, and a 404 is a plain "nothing here".
7. **Arrival:** the TV publishes each source's segments as they arrive instead of waiting for the slowest; the chapter read over HTTP is time-boxed to 4 s.
8. **Prefetch** uses the same cache keys as playback, so playback finds the warm entry.

## Review Focus

- A file with a cold open and a SkipDB `out-of-range` answer: no intro from TheIntroDB is auto-skipped (rule 2; `mergeTest.vetoDropsBlindSources`).
- A film with 9-minute credits from TheIntroDB (`end: null`): the credits segment exists (rule 3).
- Rewinding into an auto-skipped recap: not skipped again, the button shows (rule 5).
- A source timing out on the TV: the other sources' segments still arrive, and the next playback asks again (rules 6, 7).
- The Mac's skip on sparse-keyframe HEVC: lands at the segment end, the pill does not return (rule 4).

---

### Task A: Mac

**Files:** Modify `src/lib/skip-intro/index.ts` (merge, veto, credits cap, prefetch keys), `src/lib/skip-intro/theintrodb.ts`, `skipdb.ts`, `introdb-app.ts`, `aniskip.ts` (cooldowns, failure caching, `out-of-range` surfaced to the merge), `src/views/player/skip-pill-container.tsx` (skipped set), `src/views/player/hooks/use-playback-controls.ts` or the skip wiring in `player-overlay-layers.tsx` and `bp-ten-foot.tsx` (exact seek for skips only; ordinary seeks keep keyframes). Tests: new files under `tests/` named `skip-intro-merge.test.ts`, `skip-intro-veto.test.ts`, `skip-intro-skipped-once.test.ts`, `skip-intro-prefetch-keys.test.ts`.

- [ ] Tests first (fail), then implement rules 1–6 and 8, then pass. `pnpm run typecheck`, `pnpm run check` on changed files, tests green.

### Task B: TV

**Files:** Modify `android-tv/app/src/main/java/app/harbor/tv/Skip.kt` (merge, veto, credits cap, no failure caching, per-source arrival), `Chapters.kt` (time-box), `Player.kt` (credits seek vs next episode; button after seeking back; skipped-once by key). Tests: extend `SkipTest.kt`, add `SkipArrivalTest.kt`.

- [ ] Tests first (fail), then implement rules 1–7, then pass. Release build green. Commit `fix(tv): auto-skip lands where the segment ends and trusts only timings that fit the file`.
