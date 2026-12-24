# Harbor for iPhone

Date: 2026-12-24
For: whoever builds it. The owner approves this before anything is built.

## Why

The trial proved that Harbor's core, account and player work on a real iPhone 17 (iOS 27.2). Its
pages are the Mac app's, made narrow. The owner wants an app made for the iPhone, as finished as the
native Mac app, for themselves and their friends (sideloaded, no App Store).

**It has succeeded when** someone who knows Apple's own apps finds nothing in it they have to learn,
and it goes on in the background, in the small window and back again without a stutter.

**It has failed if** it reads as a Mac or web app in a phone's frame, even with every feature there.

## Decided by the owner

- Tabs: Home, Discover, Library, Search. Live TV and Sports are left out of the phone app.
- First round: watching. Home, browsing, search, title and person pages, the player with
  picture-in-picture, library, downloads, children's profiles, trackers, addons, settings.
- The Apple TV app is the model for how it feels.
- Built by helpers, to the finish of the Mac app.

## Ways considered

1. **New pages on the shared core (chosen).** HarborKit (accounts, vault, addons, ranking, watching
   rules) stays one code base with the Mac; every page is designed for the phone. Most work, and the
   only way to what was asked for.
2. **Bring the Mac's pages over and adapt them.** A third of their files are AppKit; hovering, keys,
   the sidebar and windows shape the rest. It is what the trial feels like now.
3. **A general UI for both.** Would pull the finished Mac app into it, and both would end up average.

## Rules that hold everywhere

- **The system does what the system does.** Real `TabView`, `NavigationStack`, sheets with detents,
  `Menu`, context menus, `searchable`, swipe actions, share sheet, refresh by pulling. Nothing that
  imitates them. Glass comes only from the system and lies only on controls above content.
- **Artwork first, dark, neutral.** Black page, white ink, no accent colour, no borders, no shine.
- **Type is the system's text styles** (Dynamic Type), never fixed sizes. At the largest sizes
  pages reflow; nothing is cut.
- **Everything moves the way iOS does.** Cards open with the system's zoom transition and close back
  into the card, by swipe too. Reduce Motion gives a cross-fade. Nothing appears without a
  transition. Haptics: a light tap for adding, marking and skipping, none for scrolling.
- **One hand.** What is used most lies in the lower half; no target under 44 points.
- **A name is said once.** Artwork behind a logo is the version without lettering; a logo too dark for
  its picture is drawn white; without a logo the name stands in type.
- **States are designed**: loading in the page's shape, empty with one way on, offline with what was
  saved, failed with the reason and Try again.
- 15 languages and Arabic mirrored (the player isn't), VoiceOver names on every control.
- Words are the released app's; a new one is added in all languages.
- Every rule works for all profile kinds: primary, own Stremio login, sharing one, none, child.

## Pages

**Bottom bar.** Apple's glass bar with four tabs, Search as the search role. It shrinks while
scrolling down. A second press on a tab goes back to its first page, then to the top. Each tab keeps
its own history. The profile's picture is at the top right of the first pages.

**Home.** A picture to the top edge, about two thirds of the screen: logo, one line of facts, two
lines of story, Play, add to Watchlist, dots; swiped by hand, turning by itself only when left
alone. Then Continue Watching (wide cards with logo, progress and time left; long press for the
menu), Top 10 with numerals, New Episodes, the profile's own rows in its own order. A row's title
opens all of it. Rows and their order come from the same settings as on the Mac.

**Discover.** Large title. Tiles for Movies, Shows, Anime, Collections; streaming services; rows by
taste; awards, curated lists, people. Each tile opens a page with its own rows and a filter (genre,
year, service, sort) in a sheet.

**Library.** Watchlist, Downloads, Collections, History, Calendar as a list with counts, then
recently added as a grid of three across with sort and filter. Swipe or long press to remove or mark.

**Search.** The field where iOS puts it. Before typing: recent searches and genres. Results as one
list: best match, then films, shows, people, collections; scopes to narrow it.

**Title page.** Picture to the top, logo, facts, one wide Play or Resume button that names the
episode, then Watchlist, Sources, Trailer, Download. Story (tap for all), two scores (anime three).
Seasons by a menu; episodes as wide cards with their still, progress and "Watched" in words; cast as
whole portraits; film series; more like this; details. More holds Mark watched, Hide, lists, Share.

**Sources.** A sheet, half height first. Quality, picture and sound, size and origin, best match on
top, filter in its corner. Play picks as the profile's settings say; the list opens on Sources or
when nothing is picked by itself.

**Person, collection, service, award and list pages.** A header picture, then a grid or rows.

**Player.** Lies sideways; controls in glass that leave after a few seconds: close, small window and
fill at the top left, volume at the right, skip 10 and pause in the middle, name and line at the
bottom, then subtitles, sound, episodes, more. Double tap skips, pinch fills, press and hold plays
faster, swipe down closes. Skip intro and Up Next as on the Mac. Subtitles, sound and episodes open
in panels over the running film. The line shows where the finger is, in time.
Leaving the app opens the small window by itself; closing that window pauses and keeps the place.
Coming back goes on at once, without loading. Lock screen and headphones control it. A call pauses
it, headphones taken out pause it.

**Downloads.** Go on while the app is closed; whole seasons; space shown; playable without internet,
place included. Kept out of the iCloud backup.

**Profiles and sign-in.** Harbor account needed. Who's watching at each start, except with one
profile without a PIN; Face ID may stand in for a PIN on this phone once it was typed. A child's
profile has its own Home and search, nothing over its age, and leaving it asks the PIN.

**Settings.** Behind the profile's picture, a sheet with the system's grouped list. Only what does
something on a phone: account and profiles, Stremio, addons, debrid keys, playback, subtitles,
languages, Home's rows, scores, trackers, downloads and storage, about. Written to the same places
as on the Mac.

**First start.** Sign in, choose who is watching, done. The app shows itself, no tour.

## Second round

Watching together, casting to a TV, home media servers, plugins, statistics, widgets, iPad layouts.
Until then an iPad runs the phone's pages, centred.

## Limits

- No torrent engine on the phone. A torrent plays through a debrid service, as links do.
- iOS 26 and later. English "Harbor", nothing says Beta.
- MPVKit's LGPL build only; no GPL code from other players.

## How it is made

- **The phone runs the Mac's own `AppModel` and page models**, linked file by file (`ios/shared.txt`,
  `ios/scripts/share.sh`), not copies and not a second model. It brings its own `System`, stand-ins for
  what only a Mac has (`Base`), its look (`Look`) and every page (`Pages`).
- Where a model sits in HarborUI together with AppKit, it is split off there into a file of its own and
  used by both. The Mac app's behaviour and tests stay as they are.
- `Way` keeps the tab, each tab's steps and Settings. The model asks for pages and places; `Way` shows them.
- Pictures are fetched at the size shown and decoded off the main thread.
- **The small window** (trial of 2026-12-24): mpv keeps drawing with the GPU. While the
  window is up, its layer hands mpv a texture of ours, at most 1280 px, which goes to the system's sample
  layer. No gap in the sound; back in the film within 60 ms. Where iOS refuses the GPU, mpv draws in software
  instead. Leaving with no window pauses and keeps the picture's track, so nothing loads again on return.
  On the owner's iPhone 17 the same day: GPU allowed, hardware decoding kept, 17 % CPU. A lock costs the
  decoder, so it is renewed on the way back before a picture is needed. Closing with X pauses and keeps the place (owner tried it). Still to see there: 4K HDR.

## Done means

- Unit tests for each model's rules; the Mac suite still green in both modes.
- Each page looked at in the simulator, small (iPhone SE size) and large, in English and Arabic, at
  the default and largest text size, with Reduce Motion, empty, offline and as a child.
- On the owner's iPhone 17: scrolling Home without dropped frames, first picture under 1 s from a
  warm start, back in the film within 0.3 s after leaving the app.
- A fresh reviewer reads every part against this page before it is called finished.

## Order

1. Base: tabs, navigation, look, cards, hero, picture loading. Everything else stands on it.
2. Side by side: Home and Discover; title, person and list pages with Sources; the player.
3. Side by side: Search and Library; downloads; profiles, children, settings, addons, trackers.
4. Finish: motion, languages, large text, VoiceOver, speed on the real phone, review.

After each step a build goes on the owner's phone.
