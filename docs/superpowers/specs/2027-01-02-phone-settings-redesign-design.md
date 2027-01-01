# Phone Settings redesign

For the iPhone and Android phone apps. Mockup: `.superpowers/brainstorm/27824-1798840888/content/settings-combined.html`.

## Why

Settings should look like the rest of Loaf, in the manner of District's profile screen, and open as a page of its own.

## Approaches

- **Profile hub:** glow, shortcuts, grouped rows. Fits everything; long.
- **Tiles:** current values at a glance; busier.
- **Cinema:** poster wall and a row of icons; needs a fallback for an empty library.

Chosen: the top of Profile hub with the body of Tiles.

## The page

1. **Header:** back and search buttons, a glow in the profile's colour, the face, name and @username, and a Switch profile pill. Pressing the face or name opens the profile's page.
2. **Shortcuts:** Profiles, Addons, Trackers.
3. **Watching:** Playback (wide), Subtitles, Languages, Home, Titles.
4. **Connected:** Loaf account, Stremio, Sources, Metadata.
5. **This phone:** Storage, Data usage, Advanced, About.
6. **Bottom bar** (iPhone only): the Clear to Tinted slider and its preview window, as today, on a card like the tiles'.

Rules:

- What is hidden from a profile today stays hidden. A group with an odd number of tiles makes its first one wide. Hidden shortcuts leave the others to share the width.
- A tile says its current value where there is a short true one, and nothing otherwise.
- The update notice, and Android's reminder lines, stand under the shortcuts.
- Search opens a field at the top; results are a list, as today.
- Large text or long translations turn the tiles into one column. Wide screens get more columns.

## Opening

Settings opens as a full page from the side, with the tab bar hidden, and closes by the back button or the back swipe. It replaces the sheet. Links that lead to a certain setting still land there.

The PIN pad, where one is asked, fills the same page and fades into Settings.

## Inner pages

Same black canvas and dark rounded surfaces as the tiles. Their contents and order don't change.

## Not changing

What any setting does, which settings exist, and the Mac, TV and Windows apps.
