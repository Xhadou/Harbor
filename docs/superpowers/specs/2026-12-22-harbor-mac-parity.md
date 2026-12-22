# The native Mac app beside the current one

Date: 2026-12-22
Compared: the current app's reachable pages, settings (`src/views/settings/mac-pages.ts`) and player,
with the native code on `native-ship` and the branches `native-screens` (browsing) and
`native-extras` (player and extras), read from the source. The two branches are not merged yet, and
`native-extras` is still being written, so "yes" means the code is there, not that it was tried here.

Yes: does the same job. Partly: what is missing is named. No: nothing there yet.

## The app itself

| Current app                                                        | Native |                                                                                                                                                                                                            |
| ------------------------------------------------------------------ | ------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Sign in, make an account, recovery key, sign out, delete account   | yes    |                                                                                                                                                                                                            |
| Who's watching, profile PINs, kids PIN, forgotten PIN              | yes    |                                                                                                                                                                                                            |
| 15 display languages                                               | yes    |                                                                                                                                                                                                            |
| Sidebar, Home, title page grown from the card, Reduce Motion       | yes    |                                                                                                                                                                                                            |
| Menu bar                                                           | partly | No Back, Next Section and Previous Section                                                                                                                                                                 |
| Dock menu while running and while quit                             | no     | The Dock plug-in is in the package, but nothing writes `dock-menu.json` or reads `dock-choice.json`. Until it does, the plug-in would show the old app's last menu, and its choices would only open Harbor |
| `harbor:` links                                                    | partly | Watch Together rooms only                                                                                                                                                                                  |
| `stremio:` links, opening a video file from Finder                 | no     | Left out of the package's Info.plist, so macOS doesn't offer Harbor for them                                                                                                                               |
| Updates: check, download, verify, replace, relaunch, what's new    | yes    |                                                                                                                                                                                                            |
| Beta channel, going back to an earlier version                     | no     |                                                                                                                                                                                                            |
| Back up to a file and restore, with a passphrase                   | no     |                                                                                                                                                                                                            |
| Notification centre, announcements, first-run walkthrough and tips | no     |                                                                                                                                                                                                            |
| Discord presence                                                   | no     |                                                                                                                                                                                                            |
| Interface scale, interface sounds, changing the app icon           | no     |                                                                                                                                                                                                            |

## Pages

| Current app                                                                                | Native |                                                                                                                                  |
| ------------------------------------------------------------------------------------------ | ------ | -------------------------------------------------------------------------------------------------------------------------------- |
| Home: hero, Continue Watching, New Episodes, catalogue rows, collections                   | yes    |                                                                                                                                  |
| Home: arranging in place, Top 10 numerals per row, hero source, Continue Watching pictures | no     | Rows are arranged in Settings                                                                                                    |
| Search                                                                                     | partly | No AI search                                                                                                                     |
| Discover, Movies, Shows, Anime                                                             | partly | No picks queue (Discovery Queue), Tune anime, MyAnimeList and AniList list rows, daily hero themes                               |
| Kids                                                                                       | partly | No games and facts page                                                                                                          |
| Library: saved, history                                                                    | partly | No tabs for MyAnimeList, AniList, Trakt and Simkl lists, PublicMetaDB, cloud files, My Groups, home servers or the local library |
| Calendar                                                                                   | partly | No side filters by provider, country and people; no release webhooks                                                             |
| Collections: own, film series                                                              | partly | No community collections, sending to a friend, tags as filters across collections                                                |
| People, person page                                                                        | partly | No explanation of the rank, no medals, no "born today"                                                                           |
| Studio, network, country, genre and year lists                                             | partly | The list, without the facts, people and franchises around it                                                                     |
| Award pages, anime awards, curated lists, streaming service pages                          | no     |                                                                                                                                  |
| Wrapped                                                                                    | no     |                                                                                                                                  |
| Catalogues                                                                                 | no     | Hiding, renaming and pinning catalogues on a page of their own                                                                   |
| Addons: installed, order, on and off, remove, add by address                               | partly | In Settings, no page                                                                                                             |
| Addons: community directory, details, ratings, categories, order back-ups                  | no     |                                                                                                                                  |
| Plugins                                                                                    | no     |                                                                                                                                  |
| Live TV, guide, recording, multiview, playlist films and series                            | no     |                                                                                                                                  |
| Sports                                                                                     | no     |                                                                                                                                  |
| Social profile, friends, status, shared lists                                              | no     |                                                                                                                                  |
| Downloads                                                                                  | partly | No series that download by themselves                                                                                            |
| Queue page                                                                                 | partly | The queue is in the player only                                                                                                  |

## Title page

| Current app                                                                                           | Native |                      |
| ----------------------------------------------------------------------------------------------------- | ------ | -------------------- |
| Play and Resume at the right episode, Sources, trailer, library, watched                              | yes    |                      |
| Seasons, episodes, mark an episode                                                                    | yes    |                      |
| Cast, more like this, ratings                                                                         | yes    |                      |
| Downloads from the page                                                                               | yes    | A season at once: no |
| Backdrop trailer                                                                                      | yes    |                      |
| Rate and set a status on Trakt, Simkl, MyAnimeList, AniList, PublicMetaDB                             | no     |                      |
| Reviews and comments (Trakt, AniList, Letterboxd, IMDb), translation                                  | no     |                      |
| Awards, podcasts, streaming services, production details, collections it is in                        | no     |                      |
| Pictures gallery; choosing another poster, backdrop or logo                                           | no     |                      |
| Episode page, episode ratings and reviews, order by story arc or TVDB, episode search, random episode | no     |                      |
| Reminders, drop a show                                                                                | no     |                      |
| Arranging the page's sections                                                                         | no     |                      |

## Choosing a source

| Current app                                                              | Native |                                                                 |
| ------------------------------------------------------------------------ | ------ | --------------------------------------------------------------- |
| Ranking, quality, languages, own filters, hidden by a rule               | yes    | Compared with the current app on recorded lists                 |
| Source first or instant, last source, one source per season              | yes    |                                                                 |
| Table to sort and filter                                                 | no     | One list; the Condensed and Stremio pickers aren't there either |
| Harbor's pick and its reasons, why nothing was found, addons that failed | partly |                                                                 |
| Local copy or stream, home servers                                       | partly | Downloads made in Harbor; no home servers                       |
| Cache on the service, copy link, open in browser                         | no     |                                                                 |

## Player

| Current app                                                                    | Native |                                                                    |
| ------------------------------------------------------------------------------ | ------ | ------------------------------------------------------------------ |
| Play, seek, volume and boost, speed, chapters, full screen                     | yes    |                                                                    |
| Tracks, second subtitle, sync offset, subtitle search and file, subtitle look  | yes    |                                                                    |
| Automatic subtitle sync, syncing by lines, translation, saved looks, own fonts | no     |                                                                    |
| Skip intro, recap and credits, undo; next episode; still watching              | yes    |                                                                    |
| Sources and episodes in the player, queue                                      | yes    |                                                                    |
| Picture and aspect, zoom, video dials, HDR to SDR                              | yes    |                                                                    |
| Anime4K, more shaders, Smart picture                                           | yes    |                                                                    |
| SVP motion smoothing                                                           | no     |                                                                    |
| Picture in picture                                                             | yes    | Subtitles in a window of their own: no                             |
| Casting (Google Cast, DLNA, AirPlay)                                           | yes    |                                                                    |
| Watch Together: rooms, chat, reactions, waiting, rejoin                        | yes    | Drawing on the picture: no                                         |
| Player layout editor                                                           | partly | No own icons, layout profiles, import and export, or Stremio order |
| Stats, console, screenshots, A-B loop, sleep timer, lock                       | yes    |                                                                    |
| Clip and GIF recording                                                         | no     |                                                                    |
| X-Ray, cast and queue sheet over the film                                      | no     |                                                                    |
| Content advisory at the start, clock in full screen with the end time          | partly | The clock is a layout control; no advisory                         |
| Reporting an inserted ad                                                       | no     |                                                                    |
| Playing in an external mpv                                                     | no     |                                                                    |
| Next episode downloaded ahead                                                  | no     |                                                                    |
| Media keys, Now Playing                                                        | yes    |                                                                    |

## Settings

Every row was compared by its words. Pages and rows that are there keep their names and places.

| Page             | Missing in the native app                                                                                                                                                                                                 |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| General          | Prefer a home server; prepare ahead while choosing; asking which profile and default profile at start in full                                                                                                             |
| Account          | Nuvio as provider; own picture upload; account name sync; `stremio:` link switch; addon mode for profiles                                                                                                                 |
| Trackers         | PublicMetaDB, Letterboxd, Last.fm                                                                                                                                                                                         |
| Playback         | Engine choice, bandwidth cap and speed test, seek bar look (style, height, colours, own images), Seekr previews, external player                                                                                          |
| Languages        | Right-to-left note, anime title language, translate overviews                                                                                                                                                             |
| Subtitles        | Sources page (SubDL, Subsource, OpenSubtitles keys, order), Sync page                                                                                                                                                     |
| Sources          | Services: Usenet and streaming catalogues, subscription health; Picker page; Home servers page                                                                                                                            |
| Appearance       | Card previews, tags and award marks on cards, poster size and corners, hover styles, hero size and shadow, Continue Watching sources and pictures, spoiler details, interface scale, sounds, clock, icon, startup picture |
| Shortcuts        | Search, Settings, interface scale; clip and GIF; previous channel, guide and recording; restart server. Keyboard and TV-style navigation switches                                                                         |
| Updates & backup | Beta channel, earlier versions, back-up. The update row sits in Advanced, About                                                                                                                                           |
| Advanced         | Metadata: source priority, episode order, custom poster service, local library, hide adult content; Privacy page; Repair page                                                                                             |
| More settings    | There: Video tuning, Shaders, P2P, Stream filters, Storage, Player layout, Relay (partly: no deploying of an own relay). Missing: Anime (SVP), Plugins, Badges, Award icons, Webhooks, Licences                           |

The licences and notices are in the package (`Contents/Resources/licenses`); the page that shows
them is missing.

## Before the switch

Not needed for the package or the updater to work, but a person who updates would miss them on the
first day:

1. The pages people open from the sidebar that aren't there: Live TV, Sports, Plugins, Catalogues, Addons.
2. The Dock menu, `stremio:` links and opening video files.
3. Home servers and the local library.
4. The Table picker and the subtitle sources and sync pages.
5. Back up and restore, and the licences page.
6. Favourites, reminders and badges, whose data the import can't place yet
   (`2026-12-22-harbor-mac-carry.md`).
