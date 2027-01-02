# Phone Search redesign (iPhone and Android phone)

## Intent

The Search tab and the search inside Settings should look like the rest of the app, in the way of the
District app. Before anything is typed neither should feel empty.

## Approaches

Search tab: **A, Charts** (pills, recent words, a numbered trending row, kind tiles); B, Quick finds
(denser, two-column list); C, Spotlight (one title fills the top). The user picked A, with the shared
"While typing" screen. Settings search: 1, often changed; **2, word chips**; 3, jump tiles. The user
picked 2.

## Search tab, before typing

From the top:

1. A glow at the top, the large title "Search", and a pill-shaped field of the app's own. Its hint is
   `Search “{title}”` with the first trending title, or today's hint where there is none.
2. Pills **All · Movies · Shows**. They choose what the trending row holds.
3. **Recent searches** as chips that wrap, with "Clear". Hold a chip to remove one, as today.
4. **Trending this week**: ten posters that go sideways, each with its rank as a large outlined number.
   A tap opens the title.
5. **Browse**: today's kind tiles, unchanged.

A section with nothing in it is not shown.

## Search tab, while typing

The field with "Cancel", the pills **All · Movies · Shows · People** in place of the system's scope
bar, the best match as a wide card, then the parts by kind. What is found, its order, and the states
for offline, nothing found and no TMDB key stay as they are.

## Settings search, before typing

1. **Try**: word chips (subtitles, quality, PIN, Trakt, addons, language, downloads, trailers,
   notifications, kids). A tap puts the word in the field. A word is offered only where it finds
   something for this profile in the app's language.
2. **Recently changed**: the last five settings changed on this device by this profile, each with its
   section and value. A tap goes to it, as a search result does. Hidden while empty.

## My calls

- People has no pill before typing: there is no list of trending people to show under it.
- No trending row for a child (TMDB's list isn't filtered by age) or without a TMDB key.
- A title of a locked tab is left out of the trending row.
- "Recently changed" is remembered on the device only, never synced. It starts empty after the update.
- Both apps keep their own kind tiles and result rows.

## Non-goals

No change to what search finds, to the TV, Mac or Windows apps, or to the bottom bar. No "trending
searches": nothing collects what people search.

## Left to the builder

Sizes, spacing and motion, following the app's `Theme` and `Motion`; reduced motion and large text as
the Settings page does.
