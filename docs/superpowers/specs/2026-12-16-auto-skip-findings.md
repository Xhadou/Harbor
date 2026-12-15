# Auto-skip: why it is inaccurate (findings, 2026-12-16)

The owner's report: auto-skip "doesn't work as intended in most scenarios, even on the Mac". A
read of both pipelines plus live probes against TheIntroDB, SkipDB, IntroDB.app and AniSkip
(Breaking Bad S1E2, tt0903747) found the defects below. No redesign is needed: every fix changes
existing code (merge rules, how far each source is trusted, the seek mode, caching).

## How it works today

**Mac** (`src/lib/skip-intro/index.ts`): sources are AniSkip (by MAL id), SkipDB, TheIntroDB,
IntroDB.app and the file's mpv chapters, merged in that order; an earlier source wins where
segments overlap, non-overlapping ones are all kept; segments are clipped to the file, must be
2–360 s, credits must start after 50%. The clock is mpv `time-pos`, throttled to one update per
200 ms in Rust and 100 ms in React. A segment is active inside `[start, end − 0.75 s)`. The
skip-pill container auto-skips once per segment object through a single `autoSkippedRef`, cleared
whenever the segment list changes. Auto and manual skips both call `seekTo`, which seeks with
`keyframes`.

**TV** (`android-tv/.../Skip.kt`, `Player.kt`): all five sources (including an MKV chapter read over
HTTP) are fetched once when the length is first known, awaited together, merged and cached for the
app session under `videoId|seconds`. The clock is ExoPlayer `currentPosition` every 250 ms. A skip
is an exact `seekTo`, or `playNext()` for credits when there is a next episode. Skipped segments
are kept in a set.

## Defects, most frequent first

- **D1. Mac skips land short of the segment end.** `seekTo` uses `absolute+keyframes`; mpv restarts
  at the keyframe at or before the target (the code's own comment: "several seconds on sparse-GOP
  HEVC"). Intro 60–150 s with 5 s keyframes lands at ~146 s, still inside `[60, 149.25)`: the last
  seconds of the theme play and the pill comes back; pressing again seeks to the same keyframe.
  The TV seeks exactly and is not affected. (`use-playback-controls.ts:273`)
- **D2. Duration-blind sources override SkipDB's rejection.** Proven by probes: SkipDB with a
  duration 59 s longer than its reference returns `"match":"out-of-range"` and the code drops it;
  TheIntroDB returns the same timings with or without `duration_ms` (even a false one) and
  IntroDB.app is never sent one. The merge then fills the gap with their unadjusted timings: a file
  with a 59 s longer opening skips 16 s of story and leaves the real intro playing. Both platforms.
- **D3. The file's own chapters always lose.** A titled Intro/Opening chapter is the only timing
  guaranteed to match the file, yet chapters come last in the merge.
- **D4. Segments from different sources are unioned.** Two non-overlapping intros (SkipDB 120–210
  after a cold open, IntroDB.app 0–90 from another release) are both kept, skipping 90 s of story.
- **D5. Any change in length shifts every timing; nothing rescales.** A PAL copy is 4.1% shorter
  (a 5:15 intro sits ~13 s earlier). AniSkip filters by length (404 on a mismatch); SkipDB shifts
  by a constant only when the file is shorter (adjusted at −6 s, unchanged at +4/+14, rejected from
  +24); TheIntroDB and IntroDB.app never adjust.
- **D6. Mac auto-skip remembers only one segment and is re-armed by late sources.** Rewinding into
  an already skipped recap skips it again because the ref now holds the intro; each of the five
  sources arriving later clears the ref. (`skip-pill-container.tsx:68-81`)
- **D7. Film end credits are dropped.** `MAX_SEGMENT_SEC = 360`; TheIntroDB credits with
  `end_ms: null` run to the end of the file, so 8–10 minute film credits are discarded.
- **D8. Caching and failures.** TV: an empty result after a timeout is cached for the session; the
  slowest source (25 s read timeout) holds everything back, so a recap at 0:00 has already played.
  Mac: any non-404 status puts a source on a 10-minute cooldown for every title; AniSkip caches any
  failure as empty for the session.
- **D9. Prefetch never warms the playback request.** Prefetch runs with duration 0, so its cache keys
  differ from playback's (TheIntroDB `duration_ms`, AniSkip `:0`); segments always wait for file
  load plus a round trip, and the effect refuses to act at `positionSec <= 0`.
- **D10. TV credits skip jumps to the next episode** even when the credits end well before the file
  does, losing a mid-credits scene. The Mac seeks to the credits end.

## Mac and TV differences

Seek (keyframe vs exact); ids (the TV queries IMDb sources only for `tt` titles, no TMDB, no
per-episode IMDb id, no `imdbSeason` mapping, no AniSkip for anime opened from a `tt` page);
chapters (TV reads MKV over HTTP only); credits (TV goes to next episode); remembered skips (TV
set vs Mac single ref); button with auto on (TV hides it, so after seeking back there is none);
arrival (TV once and all at once, Mac per source); settings (TV once per playback, Mac live).
Field names and defaults match (`defaults.ts:353-358`, `Skip.kt:42-48`).

## Fix list, smallest first

1. Mac: skip with an exact seek (`seek(end, "exact")`), not `seekTo`. Fixes D1.
2. Mac: a set of skipped segments keyed by `kind:start:end`, not cleared by source updates. Fixes D6.
3. Let credits that run to the end of the file exceed 360 s. Fixes D7.
4. TV: never cache an empty result after a failure; publish per source or time-box the chapter read. D8.
5. Mac: cooldown per key or honour `Retry-After`; stop caching AniSkip failures other than 404. D8.
6. Prefetch with the same keys as playback (drop `duration_ms` from TheIntroDB's key). Fixes D9.
7. Titled chapters first in the merge on both platforms. Fixes D3.
8. One segment per kind, from the highest-ranked source that has one. Fixes D4.
9. SkipDB `out-of-range` as a veto: when the length is known and SkipDB rejects a kind, drop that
   kind from the duration-blind sources (or offer the button only, never auto). Fixes D2; the main
   accuracy fix.
10. TV: seek to the credits end when it falls more than a few seconds before the file end; bring the
    TV's ids up to the Mac's. Fixes D10 and the id gaps.

## Still to confirm externally

Whether TheIntroDB's `duration_ms` ever matters and its rate limits without a key; SkipDB's
`offset_ms`/`adjusted`/`match` semantics and tolerance (about ±15–20 s, asymmetric); whether
IntroDB.app takes a duration (its `no_intro`/`no_recap`/`no_outro` flags are never read);
AniSkip's length tolerance and whether `episodeLength` could drive rescaling.

## Tests

Covered: chapter classification, the resume gate, AniSkip id resolution, the TV's merge and
settings parsing. Not covered: merge priority against chapters and conflicting sources, where a
skip lands, rewinding into a skipped segment, late sources, provider parsing (`null` ends,
`out-of-range`), a file whose length differs, caching after failures, prefetch keys, the TV's
credits-to-next path.
