# Up Next at the credits: implementation plan

**Spec:** `docs/superpowers/specs/2026-12-16-up-next-at-credits-design.md` (read it first; its rules 1–8 are the requirements).

**Goal:** the Up Next card comes up when the credits start, counts down its own seconds, and starts the next episode itself; without a credits timing the last-4% rule stays.

**Architecture:** one pure "plan" function per platform decides *when* the card appears and *how long* it counts; the player owns the tick and the "next episode" call; the cards only draw what they are given.

## Global constraints

- `lead` = `nextEpisodeLead(settingSec, durationSec)`: 0 when the setting is 0; the setting when > 0; else 4% of the length clamped to 15..45 s. Files under 150 s never get a card.
- Countdown (auto-play on): `min(lead, duration - showAt)`; and `min(5, …)` when auto-skip credits is on **and** the card sits at a real credits start. Auto-play off: no countdown, no ring.
- A credits segment "runs to the end" within 1 s (Mac) / 5 s (TV, `runsToEnd`) of the file end; unchanged.
- Keep watching / Back / Cancel: the card is gone for this playback; nothing re-arms it. Seeking back before the mark (and not having cancelled) re-arms.
- The skip pill never shows while the card is up. The "Next Episode" pill form (credits outside the lead) disappears: the card replaces it.
- Auto-skip credits with a next episode never seeks; the card with the 5 s countdown is the skip. No "Skipped the credits" notice.
- Every visible change animates as today (the cards' existing fades); no new surfaces; copy in the spec.

---

## Task A: Mac

**Files**
- Create: `src/lib/player/up-next.ts`, `tests/up-next-plan.test.ts`
- Modify: `src/views/player/skip-pill-container.tsx`, `src/components/player/skip-pill.tsx` (the `UpNextCard` and the outro decision), `src/views/big-picture/player/bp-skip-pill.tsx` (`asUpNext`), `src/views/big-picture/player/bp-up-next.tsx` (`CountdownRing` input), `src/views/player.tsx` (wire `autoPlay`, `onCountdownNext`), `src/views/settings/quality-panel/up-next-tab.tsx` (copy), `tests/skip-resume-gate.test.ts` (new props in its harness)

**Interfaces (produces)**
```ts
// src/lib/player/up-next.ts
export type UpNextPlan = { showAtSec: number; countdownSec: number | null; atCredits: boolean };
export function nextEpisodeLead(settingSec: number, durationSec: number): number; // moved here from skip-pill-container.tsx, re-exported there
export function upNextPlan(p: {
  segments: SkipSegment[]; durationSec: number; leadSec: number;
  hasNext: boolean; autoPlay: boolean; autoSkipOutro: boolean;
}): UpNextPlan | null;
export function upNextSecondsLeft(plan: UpNextPlan, positionSec: number, durationSec: number): number | null;
// null when the plan has no countdown; else max(0, min(countdown - (position - showAt), duration - position))
```
`SkipPillContainer` new props: `autoPlay: boolean`, `onCountdownNext: () => void` (the player's auto-next path: the same function `useAutoNextEpisode` calls, so "still watching" applies to it and not to Play now).
Pill props: `remainingSec`/`leadSec` become `secondsLeft: number | null` and `countdownSec: number | null`; `BpUpNext` and `UpNextCard` hide the ring / bar and the "in {s}s" when null and show "Up Next" alone.

**Steps**
1. Tests first in `tests/up-next-plan.test.ts` (node:test, as `tests/skip-intro-merge.test.ts`): credits at 1200 s in a 1500 s file, lead 45 → showAt 1200, atCredits true; credits inside the lead (1470) → showAt 1455, atCredits false; no credits → 1455; lead 0 → null; 120 s file → null; hasNext false → null; autoPlay false → countdownSec null; autoSkipOutro with credits at 1200 → countdownSec 5; without credits → 45; credits at 1200 in a 1230 s file → countdown 30 (file end caps); `upNextSecondsLeft` at showAt → countdown, at showAt+10 → countdown−10, past → 0, no countdown → null. Run: `node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs --test tests/up-next-plan.test.ts` → fails (module missing).
2. Implement `up-next.ts`; tests pass.
3. `skip-pill-container.tsx`: compute `plan` with `useMemo`; `upNextShowing = plan && positionSec >= plan.showAtSec && positionSec < durationSec - 0.5 && hasNextEpDisplay && nextEp`; while showing, the segment passed down is the outro-kind segment `{ startSec: plan.showAtSec, endSec: durationSec, source }` (the real one when `atCredits`); the auto-skip effect ignores `outro` whenever `plan` is non-null; the pill's `hasNextEp` stays; pass `secondsLeft = upNextSecondsLeft(plan, positionSec, durationSec)` and `countdownSec = plan.countdownSec`. A `useEffect` on `secondsLeft === 0` while showing calls `onCountdownNext()` once per `src` (ref keyed by the video; the container may remount, so key by `skipped.videoKey`). Delete `syntheticOutro`.
4. `skip-pill.tsx` and `bp-skip-pill.tsx`: `isOutroNext` alone selects the card (no `remainingSec <= lead` window). `UpNextCard`/`BpUpNext`: take `secondsLeft`/`countdownSec`; ring/bar only when both non-null; label "Up next in {s}s" only with a countdown.
5. `player.tsx`: pass `autoPlay={settings.autoPlayNextEpisode && !queueOrSleepArmed}` (the same gate `useAutoNextEpisode` uses) and `onCountdownNext` = the function `useAutoNextEpisode` is given (`goToEpisode(airedNext)` through its still-watching check if one exists; read `use-still-watching.ts`); `onNextEpisode` (Play now) stays as it is.
6. `up-next-tab.tsx`: the "Next episode prompt" subtitle becomes the spec's copy.
7. Fix the `skip-resume-gate` harness for the new props; `pnpm run typecheck` (never `tsc -b`); `node … --test tests/skip-*.test.ts tests/up-next-plan.test.ts tests/player-startup-readiness.test.ts`; format and lint the changed files with `pnpm --package=vite-plus@1.5.1 dlx vp fmt --check` and `… vp check --no-fmt` as CI does.
8. Do not commit (shared checkout); report.

## Task B: TV

**Files**
- Create: `android-tv/app/src/main/java/app/harbor/tv/UpNext.kt`, `android-tv/app/src/test/java/app/harbor/tv/UpNextTest.kt`
- Modify: `Player.kt` (the `upNext` state at ~381, the auto-skip effect at ~421, `outroNext`/`skip()`, the `UpNext` composable at ~946 and its `Countdown`), `SettingsPlayback.kt` (a "Next episode prompt" `ChoiceRow` after the Next episode toggle), `AppModel.kt` (`fun nextEpisodeLeadSec(): Int` reading the synced `nextEpisodeLeadSec`, −1 when unset)

**Interfaces (produces)**
```kotlin
internal data class UpNextPlan(val showAtMs: Long, val countdownMs: Long?, val atCredits: Boolean)
internal fun nextEpisodeLeadMs(settingSec: Int, durationMs: Long): Long   // 0 → 0; >0 → sec*1000; else 4% in 15_000..45_000
internal fun upNextPlan(segments: List<SkipSegment>, durationMs: Long, leadMs: Long, hasNext: Boolean, autoPlay: Boolean, autoSkipOutro: Boolean): UpNextPlan?
internal fun upNextLeftMs(plan: UpNextPlan, positionMs: Long, durationMs: Long): Long?  // as the Mac's upNextSecondsLeft
```
`UpNext(ep, meta, clock, visible, secondsLeft: Int?, progress: Float, loading, keepFocus, onPlay, onKeep, modifier)`: the ring and number only when `secondsLeft != null`.

**Steps**
1. `UpNextTest.kt` first, the same cases as the Mac's (`STUB_MAX_MS` 150 s; a 1230 s file caps a 45 s lead to 30 s; `nextEpisodeLeadMs(-1, 1_500_000) == 45_000`, `(0, …) == 0`, `(90, …) == 90_000`). `./gradlew -q :app:testReleaseUnitTest` fails to compile.
2. Implement `UpNext.kt`; tests pass.
3. `Player.kt`: `val lead = remember(clock.duration) { nextEpisodeLeadMs(model.nextEpisodeLeadSec(), clock.duration) }`; `val plan by remember(segments, next, lead) { derivedStateOf { upNextPlan(segments, clock.duration, lead, next != null, autoPlay, skipSettings.autoOutro) } }`; `upNext = plan != null && !keptWatching && !clock.ended && !asking && clock.position >= plan.showAtMs && clock.position < clock.duration - 500`; `leftMs = plan?.let { upNextLeftMs(it, clock.position, clock.duration) }`. A `LaunchedEffect(upNext, leftMs == 0L)`: when the card is up and the countdown has reached 0, once per playback (a `remember { booleanArrayOf(false) }` reset with `p`), `if (model.mayPlayOn()) playNext() else { player.pause(); keptWatching = true; asking = true }`. The auto-skip effect does nothing for `SkipKind.Outro` when `plan != null` (the card is the skip; no notice). `skipShown` already has `!upNext`. Remove the `outroNext` label (the pill never shows "Next episode" now); `skip()` keeps `skipsToNext` for the no-next case. `UpNext(...)` gets `secondsLeft = leftMs?.let { ((it + 999) / 1000).toInt() }` and `progress = plan.countdownMs?.let { 1f - leftMs / it } ?: 0f`.
4. `AppModel.nextEpisodeLeadSec()`: `(setting("nextEpisodeLeadSec") as? JsonPrimitive)?.doubleOrNull?.toInt() ?: -1`.
5. `SettingsPlayback.kt`: after the Next episode toggle, `ChoiceRow("Next episode prompt", "When the Up Next card appears, when the credits' timing isn't known. With a timing, it comes as the credits start", LEADS, current, ::leadLabel) { model.setSetting("nextEpisodeLeadSec" to JsonPrimitive(it)) }` with `LEADS = listOf(-1, 0, 30, 45, 60, 90, 120)` and labels Auto, Off, 30 s, 45 s, 1 min, 1.5 min, 2 min (the Mac's `NEXT_EP_LEADS`).
6. Build: `export JAVA_HOME=/opt/homebrew/opt/openjdk@17 && ./gradlew -q :app:testReleaseUnitTest :app:assembleRelease`; no new warnings (the only existing one is `Title.kt:227`).
7. Commit on the worktree branch: `feat(tv): Up Next comes with the credits and starts the next episode itself`.

## Review focus

1. A credits segment that starts in the first half of the file is already dropped by the merge; a plan must never put the card before 50% either (add a test: credits at 600 s in a 1500 s file after merge → not present → card at the lead).
2. Seeking back past the mark after Keep watching: the card must stay away (test the `keptWatching`/`autoNextCancelled` gate holds through a seek).
3. A stream switch on the same episode mid-credits: the card must not fire the next episode twice (Mac: the once-guard keyed by `skipped.videoKey`; TV: reset with `p`).
4. Auto-play off with auto-skip credits on and a next episode: no countdown, no seek, the card offers Play now (test on both).
5. Auto-skip credits on with **no** next episode: the seek to the credits end happens as before (test on both).
