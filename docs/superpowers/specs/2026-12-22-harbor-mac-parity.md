# The native Mac app beside the current one

Date: 2026-12-22
Compared: the current app's reachable pages, settings (`src/views/settings/mac-pages.ts`) and player,
with the native code, read from the source.

Yes: does the same job. Partly: what is missing is named. No: nothing there yet.

## The app itself

| Current app                                                                        | Native |                                                                                                                                      |
| ---------------------------------------------------------------------------------- | ------ | ------------------------------------------------------------------------------------------------------------------------------------ |
| Sign in, make an account, recovery key, sign out, delete account                   | yes    |                                                                                                                                      |
| Who's watching, profile PINs, kids PIN, forgotten PIN                              | yes    |                                                                                                                                      |
| Using it without Stremio, and signing in to Stremio later                          | yes    | The titles, addons and places kept until then go into the Stremio account                                                            |
| 15 display languages                                                               | yes    |                                                                                                                                      |
| Sidebar, Home, title page grown from the card, Reduce Motion                       | yes    |                                                                                                                                      |
| Menu bar                                                                           | yes    |                                                                                                                                      |
| Dock menu while running and while quit                                             | yes    |                                                                                                                                      |
| `harbor:` links                                                                    | partly | Rooms, titles, people, addons and editing one's own profile. A list somebody published needs a server the fork doesn't have          |
| `stremio:` links, opening a video file from Finder                                 | yes    | An addon is asked about first; a child's profile opens nothing from outside                                                          |
| Updates: check, download, verify, replace, relaunch, what's new                    | yes    |                                                                                                                                      |
| Beta channel, going back to an earlier version                                     | yes    | Both feeds are read from the releases page; nothing calls itself Beta                                                                |
| Back up to a file and restore, with a passphrase                                   | yes    | One profile's setup to a file; files go both ways between this app and the released one                                              |
| Notification centre, announcements, first-run walkthrough and tips                 | yes    | A notice opens in full, with its picture                                                                                             |
| Discord presence                                                                   | yes    | A page of a person or a studio goes out by its name                                                                                  |
| Without internet: a line that says so, places, marks and saves kept and sent later | yes    | Settings, Account says what still waits and can send it now                                                                          |
| Closing the window during a film pauses it there                                   | yes    |                                                                                                                                      |
| When something breaks: the page after a crash, Report a bug with logs              | yes    | In Settings, More settings. The same redaction as the released app; nothing goes out unless it is sent                               |
| Interface scale, interface sounds, changing the app icon                           | yes    | The icon changes. The current Mac edition pins the scale to 1 and offers neither scale nor sounds, so there is nothing to carry over |

## Pages

| Current app                                                                                                                                                   | Native |                                                                                                                                                                                          |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Home: hero, Continue Watching, New Episodes, catalogue rows, collections                                                                                      | yes    |                                                                                                                                                                                          |
| Home: arranging in place, Top 10 numerals per row, hero source, hiding its fixed parts, rows of folders from an address or a file, Continue Watching pictures | yes    |                                                                                                                                                                                          |
| Home: rows from Trakt and Simkl, places from PublicMetaDB in Continue Watching                                                                                | yes    | Read again at most every half hour                                                                                                                                                       |
| Search                                                                                                                                                        | yes    |                                                                                                                                                                                          |
| Discover, Movies, Shows, Anime                                                                                                                                | yes    | The words by time of day are not on the current Mac edition either                                                                                                                       |
| Kids                                                                                                                                                          | partly | No games                                                                                                                                                                                 |
| Library: saved, history                                                                                                                                       | yes    |                                                                                                                                                                                          |
| Trakt's watchlist among what is saved, its history among one's own; saving reaches Trakt and Simkl                                                            | yes    | Export and import are under Settings, Trackers                                                                                                                                           |
| Calendar                                                                                                                                                      | yes    | Release alerts are in Settings under Webhooks                                                                                                                                            |
| Collections: own, film series                                                                                                                                 | partly | Published collections of others need a server the fork doesn't have                                                                                                                      |
| People, person page                                                                                                                                           | partly | No explanation of the rank, no medals, no "born today": the fork's service has no data for them                                                                                          |
| Studio, network, country, genre and year lists                                                                                                                | partly | Built. Missing: the faces of a country, which the fork's service has no data for                                                                                                         |
| Award pages, anime awards, curated lists, streaming service pages                                                                                             | yes    |                                                                                                                                                                                          |
| Stats (Wrapped)                                                                                                                                               | yes    |                                                                                                                                                                                          |
| Catalogues                                                                                                                                                    | yes    | Hiding, pinning, rows on other pages; renaming a row stays with Home in Settings                                                                                                         |
| Addons: installed, order, on and off, remove, add by address                                                                                                  | yes    | On a page of its own, and in Settings                                                                                                                                                    |
| Addons: community directory, details, ratings, categories, order back-ups                                                                                     | yes    |                                                                                                                                                                                          |
| Plugins                                                                                                                                                       | yes    | The released sandbox, on a page that may connect nowhere; each request goes through a client that checks the address. No Android extensions or challenge solver.                         |
| Live TV, guide, recording, multiview, playlist films and series                                                                                               | yes    | The live picture over the guide is there, after two seconds, as in the released app                                                                                                      |
| Sports                                                                                                                                                        | yes    | No reader for pasted web pages, no clips read from YouTube, broadcasts open outside the app, no score line over a film                                                                   |
| Social profile, friends, status, shared lists                                                                                                                 | partly | The About text with its tools, the hover card, pictures from this Mac. Comments, badges and lists shown on a page need a server the fork doesn't have                                    |
| Downloads                                                                                                                                                     | yes    | Also what is streaming now, the button in the corner, several at once                                                                                                                    |
| Queue page                                                                                                                                                    | yes    | The Discovery Queue; the play queue has its own button and panel                                                                                                                         |
| A card's own menu: Play or Resume, queue, Download, watched, collections, Drop show, bring friends                                                            | yes    | One menu on every page. The queue's lines only where its button is, as in the released app. A page's empty space has its own: Back, Refresh, Resume last watched, Go to, Open my profile |

## Title page

| Current app                                                                                           | Native |                                                                               |
| ----------------------------------------------------------------------------------------------------- | ------ | ----------------------------------------------------------------------------- |
| Play and Resume at the right episode, Sources, trailer, library, watched                              | yes    |                                                                               |
| Seasons, episodes, mark an episode                                                                    | yes    |                                                                               |
| Each episode keeps its own place; episodes the trackers know as watched are ticked                    | yes    |                                                                               |
| Watching or ticking anime moves AniList and MyAnimeList, with a small sign                            | yes    |                                                                               |
| Cast, more like this, ratings                                                                         | yes    |                                                                               |
| Downloads from the page                                                                               | yes    | One episode, or a season at once                                              |
| Backdrop trailer                                                                                      | yes    |                                                                               |
| Rate and set a status on Trakt, Simkl, MyAnimeList, AniList, PublicMetaDB                             | yes    |                                                                               |
| Reviews and comments (Trakt, AniList, Letterboxd, IMDb), translation                                  | yes    | Letterboxd as the released app reads it, through the person's own bridge      |
| Awards, podcasts, streaming services, production details, collections it is in                        | yes    |                                                                               |
| Pictures gallery; choosing another poster, backdrop or logo                                           | -      | The released Mac app has none: its title page leaves the gallery out on macOS |
| Episode page, episode ratings and reviews, order by story arc or TVDB, episode search, random episode | yes    | The search in the episodes can ask the model too                              |
| Reminders, drop a show                                                                                | yes    |                                                                               |
| Arranging the page's sections                                                                         | -      | Not offered by the released Mac app either                                    |

## Choosing a source

| Current app                                                              | Native |                                                                                                                                                                                         |
| ------------------------------------------------------------------------ | ------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Ranking, quality, languages, own filters, hidden by a rule               | yes    | Compared with the current app on recorded lists                                                                                                                                         |
| Source first or instant, last source, one source per season              | yes    | The source of every episode is kept, and of a season for 120 days                                                                                                                       |
| What starts by itself                                                    | yes    | One rule for Play, the next episode, the episodes panel and a party: ready and exactly this episode first, compared on recorded cases. After 45 seconds the list is left to choose from |
| Sources that failed or were a placeholder                                | yes    | Passed over for four hours on this Mac, also after a restart                                                                                                                            |
| Asking each addon by the id it knows                                     | yes    | IMDb, TMDB, Kitsu and MyAnimeList; the switch for anime is in Settings, Sources, Filters. A title's own addon is asked first                                                            |
| A list seen in the last half hour shows at once                          | yes    |                                                                                                                                                                                         |
| Table to sort and filter                                                 | yes    | Beside the Stremio list                                                                                                                                                                 |
| Condensed: a pick, the other qualities, the rest folded                  | yes    |                                                                                                                                                                                         |
| Harbor's pick and its reasons, why nothing was found, addons that failed | yes    | In the Table                                                                                                                                                                            |
| Local copy or stream, home servers                                       | yes    |                                                                                                                                                                                         |
| Cache on the service, copy link, open in browser                         | yes    |                                                                                                                                                                                         |

## Player

| Current app                                                                    | Native |                                                                                                           |
| ------------------------------------------------------------------------------ | ------ | --------------------------------------------------------------------------------------------------------- |
| Play, seek, volume and boost, speed, chapters, full screen                     | yes    |                                                                                                           |
| Tracks, second subtitle, sync offset, subtitle search and file, subtitle look  | yes    |                                                                                                           |
| Automatic subtitle sync, syncing by lines, translation, saved looks, own fonts | yes    |                                                                                                           |
| Skip intro, recap and credits, undo; next episode; still watching              | yes    |                                                                                                           |
| Sources and episodes in the player, queue                                      | yes    | Episodes also from a tab at the edge of the picture                                                       |
| Picture and aspect, zoom, video dials, HDR to SDR, HDR                         | yes    |                                                                                                           |
| Anime4K, more shaders, Smart picture                                           | yes    |                                                                                                           |
| SVP motion smoothing                                                           | -      | The released Mac app always says it is unsupported                                                        |
| Picture in picture                                                             | yes    |                                                                                                           |
| Casting (Google Cast, DLNA, AirPlay)                                           | yes    |                                                                                                           |
| Watch Together: rooms, chat, reactions, waiting, rejoin                        | yes    | With drawing on the picture, and each other's pointers on the pages                                       |
| Player layout editor                                                           | yes    | Also places the viewers, the chat and the episodes tab. Previous and next show their word only when asked |
| Stats, console, screenshots, A-B loop, sleep timer, lock                       | yes    |                                                                                                           |
| Clip and GIF recording                                                         | yes    |                                                                                                           |
| X-Ray, cast and queue sheet over the film                                      | yes    | No X-Ray: the current Mac app has no way to turn it on                                                    |
| Content advisory at the start, clock in full screen with the end time          | yes    | The clock is a layout control                                                                             |
| Reporting an inserted ad                                                       | -      | The released app never shows the button and sends nothing                                                 |
| Playing in an external mpv                                                     | no     | Nor in the current Mac app, whose settings hide it there                                                  |
| Next episode downloaded ahead                                                  | yes    |                                                                                                           |
| Reading further ahead once the picture is there                                | yes    | Up to five minutes, unless a buffer size is chosen in Settings                                            |
| Placeholder clips: no next episode, nothing marked watched, another source     | yes    |                                                                                                           |
| After sleep, without a picture, or with a sound output that is gone            | yes    | Reconnects where it was, takes another source, or goes to the system output                               |
| Media keys, Now Playing                                                        | yes    |                                                                                                           |

## Settings

Every row was compared by its words. Pages and rows that are there keep their names and places.

| Page             | Missing in the native app                                                                                                                                                    |
| ---------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| General          | Nothing                                                                                                                                                                      |
| Account          | Nothing that can be reached: Nuvio and the addon mode have no page in the current Mac edition. An uploaded picture stays on the Mac it was chosen on                         |
| Trackers         | Taking a tracker's picture as one's avatar, and Simkl's switches for ratings on title pages. Last.fm is only a stored key in the current app; no page offers it              |
| Playback         | Nothing: mpv is its only engine                                                                                                                                              |
| Languages        | Nothing                                                                                                                                                                      |
| Subtitles        | The drift monitor switch (its findings are used nowhere in the current app)                                                                                                  |
| Appearance       | Left out on purpose: poster shine and glass drawn by the app; the player clock belongs to the player layout                                                                  |
| Shortcuts        | Restart server. Keyboard and TV-style navigation switches                                                                                                                    |
| Updates & backup | Nothing. The update row sits in Advanced, About; the back-up has a tab there                                                                                                 |
| Advanced         | Nothing                                                                                                                                                                      |
| More settings    | There: Video tuning, Shaders, P2P, Stream filters, Storage, Player layout, Badges, Award icons, Webhooks, Relay (partly: no deploying of an own relay). Missing: Anime (SVP) |

The licences and notices are in the package (`Contents/Resources/licenses`) and shown in Settings,
More settings, Licences.

## Before the switch

Nothing: every page the sidebar leads to is there.
