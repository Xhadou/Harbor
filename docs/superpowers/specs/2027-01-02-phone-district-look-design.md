# Phone apps: the District-style pages and swipeable cards

For the iPhone app (`ios/`) and the Android phone app (`android-tv/phone/`). The TV, Mac and Windows apps do not change.

## Why

Home, the "see all" pages, Discover and Library repeat one card shape, so nothing stands out. Settings and Search were
redesigned with one theme (large title, profile-colour glow, cards of different shapes). These pages take the same
theme, with District's habit of following it everywhere, not its loud colours or type.

Mockups (approved 2027-01-02): `.superpowers/brainstorm/85686-1798875478/content/` — `home-options-2.html` (option B),
`rest-in-b.html`, `swipe-cards.html`. Names and pictures in them are stand-ins.

## Goals and limits

- Each kind of section has its own shape, and the shapes work in whatever order a profile has arranged its rows.
- Nothing a page does today is lost: arrangement, renamed and hidden rows, PIN locks, child profiles, offline and
  failed states, pull to refresh, large text, VoiceOver and TalkBack.
- No new data sources (TMDB is already used), no new colours or fonts, no shine or sweep effects.

## Approaches considered

- Home: A (new shapes only), **B (the Settings and Search style)**, C (filter pills). B was picked.
- Opening a title from a browsing row: the card on tap, or on long-press with tap unchanged. **Tap** was picked,
  as District does it.

## Home

- Large "Home" title with the profile's face, over a glow in the profile's colour.
- The hero is a rounded card set in from the edges, taller than today (about 72% of the screen), with title, facts,
  Resume or Play, "+" and page dots inside it. It autoplays its trailer as today.
- Continue Watching: the latest title as one large card, the next two as small tiles beneath. The heading opens the
  full list. With fewer than three, only what there is.
- Rows with ranks (Trending) show large numbers behind the posters.
- The first unranked title row is followed by a full-width "See all …" button.
- A new "Because you watched {title}" row (see below).
- Collections are covers made of up to three pictures.
- All other rows stay poster rows. A child's Home gets the title, glow and hero card; its rows stay as they are.

## "Because you watched"

- A new Home row on both phone apps, headed with the name of the title the profile watched last.
- Its titles are TMDB's recommendations for that title, without those the profile has already watched. The first is
  the feature card (wide art, title, facts, two lines of story, Watch and Watchlist); the rest are posters beneath it,
  with "See all" as on other rows.
- My calls: it needs a TMDB key, and with none there is no row. If the last title yields fewer than five, the one
  watched before it is tried (a few at most). PIN locks apply, and a child profile does not get it. It can be hidden
  or moved with Home's other rows.

## Movies, Shows and Anime

The same treatment as Home: the rounded hero, the large Continue Watching card with two tiles, ranked numbers and
"See all", and a tap on their title rows opens the swipeable card. A child's pages get the hero; their rows and taps
stay as they are.

## Discover

- Large title and glow. The place tiles become uneven: Movies tall, Shows and Anime stacked beside it, Collections
  wide beneath. With a place locked or missing, the rest close up with no hole.
- Your Streaming stays. Awards are cards with the award's name and its short line. The canon lists are one ranked list in a
  panel; the newspaper's shows and the film registry stay poster rows of their own. Top People are round faces. Studios and networks are chips with their logos where there are logos.

## Library

- Large title and glow. Watchlist is a large card with three of its posters fanned. Downloads, Collections, History
  and Calendar are four tiles with large counts. A place that is not there leaves no hole.
- Then the recently added titles with sort and filter, as today.
- With large accessibility text, the tiles stack in one column.

## "See all" pages

- Continue Watching and New Episodes: large title; the first entry large; the rest as compact lines (picture,
  progress bar, name, what is left, play).
- Poster pages: large title and the row's note; the first title as a feature card; then the wall of posters. Filter
  and Type controls stay where they are today.

- Which pages get the large title and feature card (my call): any page that is one wall of posters, which is a row in
  full, a catalogue, a narrowed filter or a service's full list. Curated and award lists keep their own layout, and
  pages made of rows (studio, genre, service, folder) get no feature card.

## Swipeable cards

**Where a tap opens a card:** title rows and the "Because you watched" row on Home, title rows on Movies, Shows, Anime and Discover, and poster "see all" pages
(rows, catalogues and filtered grids). Everywhere else is unchanged: the hero and Search, Library, History,
Collections and "More Like This" open the title page; Continue Watching plays.

**The card:** the trailer or still on top, with close, share, sound and "Full trailer". Below: title, facts, the
story, Watchlist, Download and Sources, and a Play button pinned to the foot. Controls that a title or profile does
not have are left out, as on the title page. The edges of the neighbouring cards show at both sides.

**Gestures:**

- Sideways: the next or previous title of the same row, in the row's order, starting at the one tapped. A row that
  has more to load goes on loading.
- Up: the card grows into the full title page.
- Down: closes the card back to the poster it came from. From the full page, a pull down at the top returns to the
  card (my call).
- A light tap of haptic feedback when a new card settles in the middle, and once when a drag passes the point where
  letting go will open or close.

**Trailer:** only the middle card plays, after it has rested about a second, following the profile's existing trailer,
sound and data settings. Without a trailer the still picture stays.

**Access:** VoiceOver and TalkBack get "next title" and "previous title" actions and a close button. With Reduce
Motion the card fades instead of rising and growing. On Android, back closes the card (from the full page, back
returns to the card), and the cards are inset so the system's edge swipe still works.

## Left to the builder

Exact sizes and spacing (start from the mockups), animation curves (use the apps' `Motion` values), and how views are
split into files.

## How it is checked

Tests for the rules (which rows get which shape, which title is featured, what a swipe's list holds, which taps open
a card). Then both apps run on a simulator and an emulator, and the user judges the look and the haptics on their own
phones before any release.
