# Harbor TV: how a TV app differs from the Mac app

Date: 2026-12-06. Direction set by the owner: the Mac app is done. The native
Kotlin TV app (`android-tv/`) carries the Mac app's look and feel, but works
the way streaming services build their TV apps. It is not a port of the Mac
layout. It must stay fast and adapt to the TV it runs on (capability tiers,
`Device.kt`).

## What the streaming services do

**Netflix** (TV redesign announced May 2025, rolled out 2025; a left-rail
re-test began 2026-11-03):

- Navigation is always one press away. Back from anywhere on a page jumps to
  the menu.
  - In the shipped design the menu is a top bar: Search, Home, Shows, Movies,
    Games, My Netflix.
  - The current test moves it to a slim icon rail on the left. The rail
    expands into a panel when focus reaches it. The profile and Switch Profile
    sit at the top, then Search, Home, Shows, Movies and My Netflix. Netflix's
    stated reason is that more titles fit on screen.
- Focus is a preview. Synopsis, runtime, Top 10 and cast show while you
  browse, before any click. In the test, video for the focused title plays
  large near the top of the screen, with the logo, genre, season count,
  rating and synopsis over it. The test shows six tiles per row, with small
  labels such as "New Season" and "#1 in Shows".
- "My Netflix" is one hub for Continue Watching, My List and Remind Me.
  Categories and New & Popular moved into rows and Search, out of the menu.
- Rows react: a thumbs-up or a search adds a "because you…" row further down.

**Platform guidelines** (Android TV, Fire TV, Smashing Magazine's 2025 TV
series):

- Layout:
  - Design at 960×540 dp, with assets for 1080p.
  - Keep a 5% safe margin, 48 dp at the sides and 27 dp at the top and bottom.
    Artwork and backdrops still run to the edges.
  - The last card in a row peeks in from the edge to show there is more.
  - Keep density low: few actions per screen, short text, defaults instead
    of questions.
- Type: body text is at least about 24 px at 1080p, on a scale of 5–6 sizes.
  When in doubt, go larger. Use a dark, muted palette with no pure white, and
  keep colour for states.
- Focus:
  - It must be obvious at a glance. It is shown by scaling up, inverting the
    colours or adding a border.
  - Leave room for the scaled card so it doesn't overlap its neighbours.
  - Every action can be reached with the D-pad. Focus follows the reading
    order and never bounces between panels.
- Navigation: Up and Down change rows, Left and Right move within a row.
  - Left from the first card goes to the side menu. Prime Video and Fire TV use
    a side menu for top-level places and a top row for filters.
  - Smashing argues that a top bar costs many Up presses unless Back jumps
    there.
- Title page: title, metadata, a short description, one or two actions, then
  related rows. A series puts its seasons and episodes in one place.
- Player: the controls get out of the way. Focus starts on play or pause, and
  Down goes to the scrubber. Holding Left or Right seeks faster. Holding OK can
  open a context menu.
- Search: typing "hey there" takes about 38 presses on a TV against 9 on a
  phone.
  - Offer a grid keyboard, voice and suggestions after the first letters.
  - Treat typing as the fallback.
- Hardware: TVs run a few generations behind phones, so design for the
  weakest box. Here that is the Lite tier on the Mali-470.

## Mac and TV: same app, different shape

| Area          | Mac app                              | TV app should be                                                                         |
| ------------- | ------------------------------------ | ---------------------------------------------------------------------------------------- |
| Input         | Pointer, keyboard, hover             | D-pad only. Focus replaces hover. Back always has a meaning.                             |
| Navigation    | Floating glass sidebar, many groups  | Slim left rail, about six places. It expands on focus. Back from content returns to it.  |
| Home          | Hero plus many rows, trailers on hover | Focus-driven hero: backdrop, logo and facts for the focused card. Fewer, larger rows.  |
| Title page    | Rich page, menus, recommendations    | One screen: logo, facts, Play/Resume, one secondary action; seasons beside episodes.      |
| Search        | Type in a field                      | Grid keyboard, voice, suggestions and recent searches first.                             |
| Settings      | Eleven pages                         | A handful of TV-relevant toggles. The rest stays on the Mac and comes through the vault. |
| Player        | Full bar, many menus                 | Play/pause, scrubber, subtitles and audio, next episode. Nothing else on the bar.        |
| Look          | Glass, motion both ways              | Same colours, type and motion intent, without blur or shadows (too slow on the Mali-470). |

## Where the TV app is today (0.4.0, 2026-12-07)

- Done, each step of the order below:
  - Harbor sign-in, Who's watching with PIN, the vault and the per-profile library; progress
    and watched ticks synced by the Mac's rules; the update card; capability tiers.
  - The left rail (Search, Home, Movies, Shows, My Library, profile, Settings), with every
    screen change fading through on every tier.
  - Home: the Mac's hero carousel, wide Continue watching cards, trailers and card previews.
  - Search with its own letter grid, voice where the TV has it, recent searches and genres.
  - The title page: logo, pills, Resume, Watchlist, Trailer, seasons beside episodes, Cast and
    More like this.
  - The player: scrubber, hold-to-seek, Up Next, subtitles, audio and source, languages from the
    profile's Mac and remembered per show, skip intro, recap and credits (see Player).
  - Settings: next episode, subtitle size and the look (see Settings).
  - After 0.4.0:
    - A source that won't play (an error, or no picture in 30 s) hands over to the next ranked
      one, up to three times.
    - Holding OK on a card or episode opens its menu: Remove from Continue Watching, Mark as
      watched or unwatched, the Watchlist.
    - Continue Watching shows in the launcher's Play Next row; a program opens the title.
    - Subtitle timing in the player panel: earlier or later, a quarter second a press.
    - New episodes since the profile last watched a show (the Mac's rule): a Home row, and a
      count on the show's Continue Watching card. Hold OK on one to dismiss it.
    - Movies and Shows: a genre row at the top; a genre shows its titles in a grid that loads
      more on the way down. The profile's addons' own catalogs are rows on the page.
    - A "Because you watched …" row on Home, from the title played last (TMDB's
      recommendations, or Cinemeta's same genre without a key).
    - The rail's profile opens a menu of the other profiles; picking one fades the page through
      to theirs.
    - A "Coming soon" row on Home: each followed show's next episode in the coming month, with
      its day ("Sat", "14 Dec") in the corner; the TV's form of the Mac's calendar.
    - Rows scrolled sideways end at the closed rail's edge instead of passing under its icons.
    - The player panel is built a few seconds into playback and kept, so opening it is only the
      slide: on the Hisense its worst opening frame went from 130–400 ms to about 40 ms.
  - After 0.5.0 (the leftover features, behaviour first; the look comes in the UI pass after):
    - The player's Options tab: speed (remembered per show), picture fit (Fit, Fill, Stretch and
      forced shapes), the Mac's sound profiles and loudness evening through Android's dynamics
      processor, and a sleep timer (a time, or the end of this or the next episode).
    - Person pages from the title page's cast: TMDB's Known for, films, shows and crew rows,
      cameos and archive footage left out as on the Mac.
    - Rotten Tomatoes (critics and audience), Letterboxd, Metacritic and Trakt on the title
      page, with the OMDb and MDBList keys from the profile's Mac.
    - Discover on the rail: TMDB's in cinemas, trending, popular, top rated and on the air,
      each title in its first row only; a Collections row and an All collections page (the
      Mac's curated list) open a saga's films in release order.
    - Anime on the rail: MyAnimeList's rows from a Jikan mirror, franchises folded to their first
      entry; a card opens as its Kitsu entry (ARM maps the ids), served by anime-kitsu when no
      anime addon is installed.
    - Trakt and Simkl, per profile as on the Mac: each profile other than the primary uses
      the primary's connection or its own, chosen in Settings (profiles from before the
      choice start on the primary's). A connection is made on the TV with a code typed on
      another device, or arrives from the Mac through that profile's vault; a disconnect
      anywhere disconnects that profile everywhere (newest change wins). A profile using
      the primary's can't disconnect it. The keys typed on the Mac (TMDB, TheIntroDB…)
      follow the same choice. Playback sends start, pause and stop (watched from 90%,
      nothing under 150 s). The Mac carries its other sign-ins the same way (MyAnimeList,
      AniList, PublicMetaDB, Letterboxd, the sports key, IPTV playlists; Last.fm stays one
      for the account); the TV uses Trakt, Simkl, MyAnimeList and AniList. Nuvio, media
      servers, Plex and the TVDB token stay per device.
    - MyAnimeList and AniList progress, per profile with the same own-or-primary choice: the
      connection comes only from the Mac through the vault (Settings says to connect it there;
      Disconnect is two presses and travels). A Kitsu anime past 90 s goes to Watching when it
      isn't on the list or is still planned; from 70% the episode is written as progress
      (never backwards, completed at the last episode), or on a finished title counted as a
      rewatch, its last episode completing it with one more rewatch, as the Mac's sync.ts.
      AniList finds the later cour of a split franchise. The Mac's auto-sync and count-rewatches
      settings are followed. MyAnimeList's token is refreshed through Harbor's proxy and written
      back to the vault; one a service refuses is cleared on the TV only. Titles opened by IMDb
      id aren't matched.
    - Stremio, per profile as on the Mac: a profile other than the primary (not a kid) uses
      the primary's login or its own, switched in Settings. The switch rewrites that profile
      in the account's roster, so every device follows. Its own login comes from its vault,
      or is signed in on the TV and sealed into the vault, where the Mac takes it up.
    - Skips from the file's own MKV chapters, read with a ranged request since Media3 doesn't
      expose them, after the skip services as on the Mac.
    - Signing out or disconnecting in Settings and on Who's watching asks for a second press.
- Not yet:
  - Measuring the skip pill on the Hisense TV (Mali-470); the player panel is measured there.
  - The Mac's settings reach the TV only once a Mac build with 13d757d1f has synced.
  - No ad or fingerprint skip sources (the Mac's own data).
  - Trakt and Simkl scrobbling is unit-tested but not yet run against a connected account.
  - Sound profiles are applied (DynamicsProcessing is created) but not yet checked by ear.
  - The launcher row on the Hisense is unchecked: its own launcher may not show Play Next.

## Proposed order (done)

1. **Shell:** the left rail and Back-to-rail; the Home header cleaned up.
2. **Home that previews on focus:** backdrop, logo and facts follow focus.
3. **Title page, TV-shaped:** Resume or Play, Library toggle, seasons beside episodes, More like
   this.
4. **Search:** grid keyboard, voice, suggestions, recent searches.
5. **My Library, Movies, Shows:** filtered rows and grids, reusing Home's pieces.
6. **Player polish:** a clear scrubber focus, hold-to-seek, next episode, a subtitles and audio
   panel.

Each step is measured on the TV (`dumpsys gfxinfo`, release build) before it counts as done.

## Sources

- [Netflix: new TV layout (Tudum)](https://www.netflix.com/tudum/articles/netflix-new-tv-layout)
- [Netflix Help: update to the TV experience](https://help.netflix.com/en/node/321880164349028)
- [Engadget: Netflix overhauls its TV app](https://www.engadget.com/entertainment/streaming/netflix-overhauls-its-tv-app-with-a-fresh-ui-and-responsive-recommendations-121511958.html)
- [What's on Netflix: left sidebar re-test](https://www.whats-on-netflix.com/news/netflix-tv-app-redesign-test-sidebar-menu/)
- [Android: Design for TV](https://developer.android.com/design/ui/tv/guides/foundations/design-for-tv)
- [Android: TV layouts](https://developer.android.com/design/ui/tv/guides/styles/layouts)
- [Smashing Magazine: Designing for TV, part 2](https://smashingmagazine.com/2025/09/designing-tv-principles-patterns-practical-guidance/)
- [Amazon Fire TV design guidelines](https://developer.amazon.com/docs/fire-tv/design-and-user-experience-guidelines.html)

## Title page (built 2026-12-07)

Follows the Mac's macOS title page (`views/detail.tsx`, `detail/title-plate.tsx`,
`detail/mac-title-button.tsx`, `detail/pill.tsx`):

- The backdrop over 78% of the screen, with the trailer behind it, with its sound, on
  every tier (since 2026-12-09). The poster stands in as a wash until the backdrop arrives.
- The logo (the name in large type when there is none), the facts as pills, then
  Play or "Resume S1:E3", Watchlist, and Trailer.
- Watchlist is the Mac's: a Stremio library bookmark, plus the profile's owner record in
  the vault's `sealed.library` for a profile that shares a login. Taking a title out
  leaves the cloud copy while another profile on the login still has it.
- Trailer plays full screen with sound, on every tier.
- The age rating sits in a thin outline beside the facts (TMDB `release_dates` or
  `content_ratings`, the owner's region, else the US).
- Under the hero: the synopsis (four lines), then "Episodes" with the seasons beside
  it and the season's episodes as the Mac's cards. Each card has its still, number,
  watched tick, progress, air date and two lines of overview.
- Sources slide in from the right over the page. Back closes them and returns focus to
  what opened them.
- Lite: no gradients over the picture, only a fade along its foot. Opening runs at a
  6 ms median; moving through the episodes at 8 ms, 26 ms at the 90th percentile.
- The page ends with About, as the Apple TV app's title pages do: the whole synopsis and the
  facts and ratings on panels. It replaced the Mac's "Show more" (`detail/synopsis.tsx`).
- Under the episodes, in the Mac's order: "Cast · N" (`detail/media-rails.tsx`,
  `cast-card.tsx`), then one "More Like This" row joining TMDB's recommendations and
  similar titles, as macOS does. The cards are the Home row cards, previews included.
  - TMDB is asked with the key the owner typed on their Mac. It reaches the TV sealed in
    the profile's `vault` section (`settings.tmdbKey`). The same requests as
    `tmdb/tmdb-details.ts`: `find/{imdb}`, then the title with
    `credits`/`aggregate_credits`, `recommendations`, `similar`.
  - Without a key: the cast by name from Cinemeta, with initials for photos, as the Mac's
    `DetailProviderCastRail`; no More Like This. The Mac's Trakt fallback isn't on the TV.
  - A More Like This title opens by its IMDb id (TMDB `external_ids`), so Cinemeta serves
    its page. Back returns to the first title with focus on the card that was opened.
  - The cast row holds 24 at most: a series' cast across seasons runs to hundreds.
  - With focus in these rows the hero is out of sight, so its trailer pauses; so does any
    scroll down to the episodes, its sound falling away first.
  - After More Like This, as Netflix orders them: **Trailers & More**, every YouTube trailer,
    teaser and clip TMDB lists (`videos`), ranked as the Mac's `tmdb-trailers.ts`, each
    played full screen with sound; Back lands on the card again.
- Lite, Dexter: Resurrection, first walk into the rows (photos decoding) 10 ms median,
  30 ms at the 90th percentile; moving along loaded rows 9 ms, 24 ms.

## Player (built 2026-12-07)

Follows the Mac's player (`views/player.tsx`, `components/player/`), shaped for the remote:

- Chrome over the picture: the logo (or the name), "S1 E02 · title", the seek bar with the
  time, "X left" and "Ends h:mm", then Previous, −10, Play/Pause, +10, Next. A film has no
  Previous or Next. Focus starts on Play/Pause; Up reaches the seek bar.
- The chrome hides after 4.6 s of playing, as on the Mac. A paused film keeps it up. With it
  hidden, Left/Right scrub and show only the bar for 1.8 s (the Mac's peek); Up/Down/OK bring it back.
- Seek bar: focus thickens the track, rings it and shows a knob, so where focus is reads at a
  glance. Presses gather into one seek 420 ms after the last. The step is 10 s, then 30 s after
  10 presses and 60 s after 26, so holding Right crosses an episode in a few seconds. While a seek
  is pending a blue mark stays at the real position.
- Up Next (the Mac's `skip-pill-container.tsx`): in the last 4% of an episode, at least 15 s and
  at most 45 s. The card shows the next episode's still, name and a countdown ring, with Play now
  and Keep watching; focus starts on Keep watching. At the natural end the next episode plays. It
  keeps the source family (the stream's `bingeGroup`, else the same addon, else the best stream),
  as the Mac does. Episodes under 150 s never auto-advance.
- Back: Up Next first (keep watching), then the chrome, then out to the title page.
- Lite, X-Men: 6 ms median, 18 ms at the 90th percentile and 30 ms at the 99th, while waking,
  scrubbing and hiding the chrome. Nothing is drawn while the chrome is hidden.
- Subtitles, audio and source (the Mac's player menus): one panel slides in from the right, opened
  by the button after Next. Tabs select on focus. Subtitles lists Off, then languages (the TV's own
  and English first), each with its variants: tracks in the file and the subtitle addons' files.
  Audio names language, codec and channels. Source lists the title's streams with the one playing
  ticked; switching keeps the position. A choice closes the panel; Back closes it too.
- Where playback starts, by the Mac's rules (`track-preferences.ts`): what was chosen for the
  show on this TV first (kept per profile across launches, the last 200 shows, as the Mac's
  `player-prefs.ts`), then the profile's `preferredSubLangs`, `preferredAudioLangs` and
  `subtitlesOffByDefault` from its synced `settings` section, else the TV's language and English.
  Japanese is dropped for a title that isn't anime, and "Original" audio means Japanese for anime.
  Subtitles start from the file's own tracks; an addon's subtitle starts by itself only in the
  language chosen for the show, since the Mac only auto-picks one after checking its timing and
  adding one prepares the video again. Nothing found: no subtitles, as on the Mac.
- An addon subtitle is added by re-preparing the video at the same spot (Media3 can't add one to
  a playing item); another source of the same video starts with it. No subtitle delay: Media3 has
  no setting for it.
- The Mac used to send its `settings` section only after a setting changed, so no device had it.
  Since 13d757d1f a Mac sends any section the server has never held on its next pull; until a Mac
  build with that runs, the TV uses its own language.
- Skip intro, recap and credits (the Mac's `skip-intro`): AniSkip for Kitsu anime, then SkipDB,
  TheIntroDB (with the profile's sealed key if it has one) and IntroDB.app by IMDb id, merged in
  that order, then the file's MKV chapters (by name, or for untitled anime themes by place and
  length), and filtered as the Mac does (2 s to 6 min, credits only in the second half, ending
  750 ms early). The ad and fingerprint sources need the Mac's own data, so the TV leaves them out. A pill at the bottom right reads "Skip intro", "Skip recap" or "Skip
  credits", or "Next episode" for credits when there is one; it sits above the seek bar while the
  chrome shows and takes focus while it is hidden, so OK skips. Back dismisses it. The profile's
  `autoSkipIntro`, `autoSkipRecap`, `autoSkipOutro`, `showSkipButton` and `skipButtonHideSec`
  come from its Mac; an automatic skip says so for a moment. Checked on Black Clover S2 E08:
  intro 0:35 to 1:59, credits from 22:20.
- Subtitles rise above the chrome while it shows, so the buttons never cover them.
- Lite on the emulator, Black Clover: the panel costs what the chrome alone does (17 ms median,
  22 ms at the 99th percentile, the emulator's GPU setting both). English subtitles picked on
  S2 E08 came on by themselves on S2 E09.

## Settings (built 2026-12-07)

Under the profile and account rows, three buttons that step through their values on OK:

- Next episode, On or Off: whether the next episode starts by itself at the end. It starts from
  the profile's Mac (`autoPlayNextEpisode`); a change here holds for this TV and profile only, as
  the TV never writes the Mac's settings. Off, the Up Next card still offers the episode, without
  its countdown, as the Mac's pill does.
- Subtitle size, Small, Medium, Large or Extra large, for this TV: a TV is read from across the
  room, so the Mac's size doesn't carry. Medium is Media3's default and leaves a styled file's
  own sizes alone; another size replaces them.
- Look, Auto, Lite, Standard or Premium. A chosen look holds even when frames are slow; Auto
  forgets past step-downs and measures the TV again.

## Owner's decisions (2026-12-06)

- Navigation: **slim left rail** that expands on focus; Back from content goes to it.
- Places: Search, Home, **Movies, Shows, My Library, Settings on the TV**. Not Anime or Live TV.
  (2026-12-07: Discover and Anime added at the owner's request; Live TV and Sports stay off.)
- Focus preview **by tier**: backdrop, logo and facts on every TV; a trailer after about 2 s only on Standard and Premium.
  (2026-12-09, replaced: trailers play on every tier, with their sound and no mute control on
  the page; a rested poster opens in place to 16:9 and plays its trailer inside; Settings
  holds "Trailers while browsing: With sound / Muted / Off". After three episodes in a row with
  no press, the player asks "Are you still watching?". Anime's sidebar mark is a torii.)
- Search input: **own grid keyboard and voice**. Not the system keyboard.
