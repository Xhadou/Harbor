# Harbor TV: the finish pass

Date: 2026-12-09. Scope: `android-tv/` (native Kotlin, Compose for TV).

## Why

The owner's verdict on 0.7.0: next to Netflix or the Apple TV app on tvOS, "everything feels
unfinished and unpolished like most of android feel". The 2026-12-08 direction stands (Apple TV
feel, carousel then follow-focus hero, mixed cards, any screen may be rebuilt). This pass is about
finish: how focus looks, how screens open and close, how pages scroll, how words sit on artwork.

## Goals

- Nothing on screen reads as stock Android: no focus outlines, no chip rows of facts, no hard
  clips, no content cut mid-scroll, no screen change that is only a fade.
- The same finish on every tier. Tiers pick cheaper means, never a different look.
- Every feature keeps working, for every kind of profile.

## Not in this pass

- New features beyond the three behaviour choices below.
- A release. Work is committed locally only.

## Decisions the owner made (2026-12-09)

1. **Play** on a title page always shows the source list.
2. **Continue Watching** cards resume at once; the title page is behind a held OK.
3. **Navigation** stays a hidden slide-in sidebar, with a small pill at the top left (profile
   picture and current place) to show it exists.

## Approaches considered

- **Polish in place:** fix the listed defects screen by screen. Cheapest, but the shared causes
  (focus look, screen transitions, scroll rules, shade) would be fixed many times over.
- **Rebuild on tv-material components:** adopt the library's `Card`, `Surface` and carousel.
  Rejected: their focus look is the Android look the owner is objecting to, and their shadows
  are the ones measured too slow on the Mali-470.
- **Chosen: foundations first, then each screen on top of them.** One focus look, one way
  screens open, one scroll rule and one artwork shade, then Home, the title page, the player and
  the remaining screens rebuilt on those.

## Design

### Foundations

- **Focus:** a lift with a soft shadow, on every tier. The shadow is a small blurred bitmap made
  once and drawn nine-sliced under the focused card (one focused card at a time, so a handful of
  quads). No `shadowElevation`, no outline, and nothing laid over the artwork: the owner found the
  wash and sweeping glint over a focused card cheap (2026-12-09), so only a faint hairline edge
  is left.
- **Opening a title:** the screen change is anchored on the card pressed: the page leaving grows
  toward that card, a copy of the card's picture pushes through and dissolves, and the page
  arriving settles from the same point. Back runs the same in reverse into the card left.
- **Scrolling:** pages move in stops, so nothing rests half cut; what passes the top fades out
  before it reaches the edge.
- **Words on artwork:** the stage's shade gains a softened (blurred) copy of the picture under
  the words, painted into the bitmap once as it loads, so text reads on any artwork at no cost
  per frame.

### Home and shelves

- The focused title's logo, facts and words sit directly above the focused row, anchored to it.
- The sidebar pill at the top left; pages leave it room.
- A Continue Watching card resumes with the source it last played from (kept per profile and
  title); when that source is no longer offered, the page opens straight on the source list.
- Genre grids move a whole line at a time.

### Title page

- Top: logo, one line of facts with ratings, synopsis, actions. No chips.
- Seasons in a scrolling row; episodes, cast and related titles as stops; an About section ends
  the page.
- Sources arrive over a dimmed page.

### Player

- Same focus look and motion as the rest; a time readout that follows the playhead while
  seeking; the panel restyled to match.

### Remaining screens

- Settings rows use the width; Library, Who's watching and the hold menu take the shared focus
  look.
- Search results are a grid four across beside the keyboard that moves a line at a time; recent
  searches and genres are light chips, as faint as the keys at rest.
- Person and collection pages move in stops as the title page does (`Stops.kt`, shared): the top
  stays while the focus is in the first row. A person's page ends with About (the whole
  biography and their facts on panels); Back from it lands on their cast card.
- Sign-in, Harbor account and tracker-link screens share one centred page laid out as Who's
  watching is; the PIN pad's keys take the shared lift.

## Left to the builder

Exact sizes, timings and easings, judged on the emulator at each tier with screenshots, and
frame times checked with `dumpsys gfxinfo`. The Hisense was not reachable on 2026-12-09; the Lite
means above follow what was measured on it earlier.
