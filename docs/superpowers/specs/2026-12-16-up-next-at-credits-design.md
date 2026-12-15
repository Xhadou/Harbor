# Up Next at the credits

Date: 2026-12-16. Platforms: Mac (mouse player and the ten-foot player) and Harbor TV.

## Intent

The Up Next card (the next episode's still, its name, a countdown ring, Play now and Keep
watching) comes up when the end credits start, not in the last 4% of the file. A viewer who
sees the credits roll sees the offer at the same moment, as on Netflix and Apple TV. Credits
timings come from the skip sources (chapters, AniSkip, SkipDB, TheIntroDB, IntroDB.app), as
merged by the auto-skip work of the same day (`2026-12-16-auto-skip-accuracy.md`).

## Today

- **Mac** (`skip-pill-container.tsx`): a real credits segment shows the pill as "Next Episode"
  while more than the lead remains; only inside the lead (4% of the length, 15 to 45 s, or the
  user's `nextEpisodeLeadSec`) does it turn into the Up Next card. Without a credits segment,
  a synthetic one covers the lead. The ring counts the seconds left in the file. The next
  episode starts when the file ends (`use-auto-next-episode.ts`), never from the card.
  Auto-skip credits on: a seek to the segment's end at the credits' start (`onSkip(endSec)`).
- **TV** (`Player.kt`): the card shows only in the lead (the same 4% rule), counting the
  seconds left in the file; the next episode starts when the file ends. Auto-skip credits on:
  the next episode starts the moment the credits begin, before the card is seen.

## Goals

1. With a credits timing and a next episode, the card appears when the credits start.
2. The ring counts down to the moment the next episode starts, and starting it is the card's
   doing, not the file's end.
3. Without a credits timing, the card keeps the last-4% rule exactly as today.
4. Without a next episode (a season's or series' last episode, a film), the pill says "Skip
   credits" and seeks, as today.
5. The Mac's mouse player, the Mac's ten-foot player and the TV behave the same and look as
   they do now: no new surface, no new setting.

## Non-goals

- A new end screen, or changes to the end-of-series recommendations screen.
- Skipping to a mid-credits scene from the card (the credits skip, with no next episode,
  handles that under the auto-skip plan).
- Changing when the Mac asks "Are you still watching?" (that stays on the auto-play path).

## Rules

Let `lead` be the Mac's `nextEpisodeLead(setting, duration)`: 0 when the prompt is off, the
user's seconds when set, else 4% of the length clamped to 15..45 s. The TV uses the same
formula on the profile's synced `nextEpisodeLeadSec` (today it hard-codes the 4% rule and
offers no setting); Settings › Playback gains a "Next episode prompt" choice row with the
Mac's options (Auto, Off, 30 s, 45 s, 1 min, 1.5 min, 2 min) writing that field.

1. **When the card appears.** With a next episode and `lead > 0`:
   - a credits segment with `start < duration - lead`: at `start`;
   - otherwise (no credits segment, or one inside the lead already): at `duration - lead`.
   The card never appears before the lead is known, and never for a file under 150 s.
2. **What the ring counts.** The card's own countdown, from its appearance:
   - auto-play next episode **on**: `countdown = min(lead, duration - shownAt)` seconds, and
     with auto-skip credits also on, `min(5, …)`: the viewer asked for credits to go, so the
     card gives only a moment to say Keep watching;
   - auto-play **off**: no ring; the card offers Play now and Keep watching and stays until
     one is pressed or the file ends.
   At zero the next episode starts. Reaching the end of the file first also starts it, as
   today (auto-play on only).
3. **Keep watching** hides the card for the rest of this playback and cancels the countdown;
   nothing brings it back, not the last-4% mark either. Back does the same.
4. **Play now** starts the next episode at once. "Are you still watching?" (TV: `mayPlayOn`;
   Mac: `stillWatching`) applies to the countdown's zero and to the file's end, never to a
   press.
5. **Seeking.** Seeking back before the card's mark re-arms it: it appears again when the
   mark is passed again, unless Keep watching was pressed. A seek past the mark while the
   card is up leaves it up.
6. **No next episode.** The credits segment shows the pill "Skip credits" and seeks to its
   end, or, when its end is the end of the file, to the end of the file. Auto-skip credits
   does the same without the pill. Unchanged.
7. **The skip pill and the card never show together.** While the card is up the pill is
   hidden, even for an intro timing that overlaps (a bad timing); the card wins.
8. **Auto-skip credits with a next episode** no longer jumps blind: the card comes up at the
   credits' start and the short countdown (rule 2) starts the next episode. The "Skipped the
   credits" notice is not shown; the card is the notice.

## Where it lives

- Mac: `src/lib/player/up-next.ts`, a pure module: `upNextMark(segments, durationSec, lead)`
  returns the second the card appears at, or null; `upNextCountdown(settings, lead, remaining)`
  returns the seconds to count. `skip-pill-container.tsx` uses both and owns the timer that
  calls `onNextEpisode` at zero (today it already receives `onNextEpisode`). `bp-up-next.tsx`
  and `skip-pill.tsx`'s Up Next form take `countdownSec` and `secondsLeft` instead of
  `remainingSec`/`leadSec`; their ring and label are otherwise unchanged. The "Next episode"
  pill form (a credits segment outside the lead) goes away: the card replaces it.
- TV: `Player.kt`'s `upNext` derived state becomes `UpNextPlan` in `UpNext.kt`, a pure class
  with the same two functions and tests in `UpNextTest.kt`; the countdown is a `LaunchedEffect`
  in `Player.kt` that ticks once a second and calls `playNext()` (through `mayPlayOn`) at zero.
  The card's `Countdown` shows the plan's seconds instead of the file's remainder.
- Settings copy, Mac (`up-next-tab.tsx`) and TV (Settings › Playback): "When the Up Next card
  appears before an episode ends, when the credits' timing isn't known. With a timing, it
  appears as the credits start."

## Approaches considered

- **A. Card at the credits' start, counting the whole credits** (ring runs 2 to 3 minutes):
  honest but the ring is meaningless at that length and Netflix never does it. Rejected.
- **B. Card at the credits' start with the lead-length countdown** (chosen): the ring means
  what it meant, the card just comes earlier.
- **C. Keep the pill "Next Episode" through the credits and the card in the lead** (today):
  the user asked for the card to come with the credits. Rejected.

## Test gaps to close

Pure-logic tests on both sides for rules 1, 2, 3 and 6: a credits segment outside the lead
(card at its start), inside the lead (card at the lead), none (card at the lead), lead 0
(no card), file under 150 s (no card), auto-play off (no countdown), auto-skip credits on
(5 s), a credits segment with no next episode (pill, not card).
