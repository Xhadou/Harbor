# What the native Mac app takes over from the app before it

Date: 2026-12-22
Code: `macos/Harbor/Sources/HarborKit/Carry/`, tests in `Tests/HarborKitTests/Carry/`.

The first start of the native app as `app.harbor.mac` reads what the web-based app kept on this Mac
and puts it where the native app looks for it. It happens once, before the first window.

- The old storage is only read: WebKit's local storage database is copied, with its journal, to a
  temporary folder and opened there. It works while the old app runs. Nothing is deleted, so a
  later version can still take what this one leaves.
- What the native app or the account already holds is never replaced.
- When another account is signed in to the native app, nothing is taken.
- The session and the keys go from the old app's Keychain item to the native app's own items.
  Same bundle id and same signing team: macOS doesn't ask. A refusal leaves the rest of the import
  as it is, and Harbor asks to sign in.
- If the storage can't be read, it is tried again on the next two starts, then left.
- Beside the old app (`app.harbor.mac.native`) nothing is taken: two apps with one session would sign
  each other out.

Names below are without the leading `harbor.`; `<p>` is a profile, `<a>` an account.

## Taken

| Stored as                                                                    | What                                                                                                          | Goes to                                                  |
| ---------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------- |
| `theme-session.shared` (Keychain), `account.owner`, `account.ended`          | the Harbor sign-in                                                                                            | Keychain and `harborUserId`, `harborUser`, `harborEnded` |
| `vault-key.v2.<a>`, `vault-password.v1.<a>` (Keychain)                       | the keys that open the account's sealed data                                                                  | Keychain, `vaultKey.<a>`, `passwordKey.<a>`              |
| `session.v1.<a>`, `sync.session-order.<a>`                                   | this device's place in Active sessions                                                                        | same meaning                                             |
| `profiles.v1`, `sync.idmap`                                                  | read to match this Mac's profiles to the account's                                                            | `roster` until the account answers                       |
| `settings`, `settings.shared`, `settings.<p>`                                | the settings that stay on a device (window, player, picture, output device and so on), shared and per profile | device settings                                          |
| `mac.settings.showAll`, the display language                                 |                                                                                                               | `settings.showMore`, `uiLanguage`                        |
| `pin.v1.<p>`, `parentpin.v1.<p>`, `pintries.v1`                              | PINs, and the wait after wrong tries                                                                          | PIN store                                                |
| `collections.v1`, `collections.<p>`, `pagecollrows.v1`                       | collections and which pages show them                                                                         | same                                                     |
| `pinnedcatalogs.v1`, `pageRows.<page>`                                       | pinned catalogues, order and hiding of rows                                                                   | same                                                     |
| `search.recent`, `search.recent.<p>`                                         | recent searches                                                                                               | same                                                     |
| `newEpisodes.dismissed.<p>`                                                  | dismissed new episodes                                                                                        | same                                                     |
| `anime.detected.v2`                                                          | titles known to be anime                                                                                      | same                                                     |
| `playback-history.v1.<p>`, `playback-online-source.v1.<p>`, `season-lock.v1` | the sources of episodes, titles and seasons: addon and release. Links were never stored                       | last sources                                             |
| `player.prefs.v1`                                                            | audio and subtitle language chosen per show                                                                   | show languages                                           |
| `queue.v2.profile.<p>`                                                       | the queue                                                                                                     | queue                                                    |
| `player.chrome.profiles.v1`                                                  | the active player layout                                                                                      | player layout                                            |
| `downloads.v1`                                                               | the downloads list; the files stay where they are                                                             | downloads list                                           |
| `media-server.connections.v1`                                                | each profile's home servers with their settings; their lists are read from the servers again                  | same, under the account's profile ids                    |
| `media-server.token.v1.<p>.<id>`, `plex-auth.device.v1.<p>` (Keychain)       | the sign-in to each server, and the id Plex knows this Mac's Harbor by                                        | Keychain, same names                                     |
| `library.local.v1`, `library.local.removed.v1`                               | local files, where the list was still in the local storage, and those taken off it                            | `local-library.json`                                     |
| `mal.rewatch-done.v1`, `anilist.rewatch-done.v1`                             | finished anime already sent to the trackers                                                                   | same                                                     |
| `hero-muted.v1`, `hero-known-audio.v1`                                       | trailer sound                                                                                                 | same                                                     |
| `together.name`, `together.clientId`, `together.followHostExit`              | Watch Together                                                                                                | same                                                     |
| `reminders.v1.<p>`, `reminders.unseen.v1.<p>`                                | reminders for new episodes and seasons                                                                        | same                                                     |
| `sub.presets.v1`, `subtitle.memory.v1`, `subtitle.autosync.v1`               | saved subtitle looks, the subtitle chosen per file, its sync                                                  | same                                                     |
| the `fonts` folder (`harbor-custom-*`)                                       | uploaded subtitle fonts; the folder is the same, so nothing is copied                                         | same                                                     |
| `streamBadges.v1`, `awardpacks.v1`                                           | badges of one's own on the sources, award icon packs                                                          | `stream-badges.json`, `award-icons.json`                 |
| `hiddenepisodes.v1`, `hiddenepisodes.v1.<p>`                                 | hidden episodes                                                                                               | same, by the account's profile id                        |
| `onboarding`, `announce.seen`                                                | that this Mac is set up, tips already told, the last announcement seen                                        | same                                                     |
| `curfew.<p>`                                                                 | the kids' time used today                                                                                     | same                                                     |
| `update.pending`, `update.dismissed`, `update.channel.v1`                    | the update in progress, the version put off, whether early builds are taken                                   | updater                                                  |

## On the account already

The native app gets these at its first sync, so they are not read from the Mac.

| Stored as                                                                                                                                           | What                             |
| --------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------- |
| `profiles.v1` (names, pictures, kids rules), `profile-keys.v1`                                                                                      | profiles                         |
| synced settings, home rows, anime rows, navigation, streaming services, sealed settings                                                             | settings                         |
| `auth.<p>`, `trakt.session`, `simkl.session`, `mal.session`, `anilist.session`, `settings-secrets.v1`, `credential-sources.v1`, `signins.stamps.v1` | sign-ins and API keys, sealed    |
| `iptv.playlists.v1`                                                                                                                                 | playlists, sealed                |
| `localcw.*`, `watchlist.*`, `resume*`, `moviewatched.*`, `manualwatched.*`, `manualunwatched.*`, `watchedFlag.*`, `watchedby.v1`, `cw.dismissed.*`  | progress, library, watched marks |
| `installed-addons.*`, `addons.disabled.*`, `addonOrder`                                                                                             | addons                           |

A change made while offline and not sent before the switch (`sync.queue`, `stremio.write-queue.v1`,
`trakt.pendingstops.v1`, `simkl.pendingwatched.v1`, `publicmetadb.pendingresume.v1`) is not taken.
Opening the old app online once before updating sends it.

## Not taken yet: the native app has no place for it

These stay on disk, unread. Each should be added to the import together with its feature.

| Stored as                                                                                                                                                    | What                                                                           |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------ |
| `feed.saved.*`, `feed.skipped.*`, `feed.blocked.*`, `feed-prefs.v2.*`, `discover.v1.*`, `surprise.recent.v1`                                                 | saved and skipped picks, Discover's taste                                      |
| `player.volume.v1`, speed and subtitle delay per show in `player.prefs.v1`                                                                                   | volume; the native app starts at its own                                       |
| `player.chrome.*` other than the active one                                                                                                                  | further player layouts, the Stremio-order layout                               |
| `lastseason.v1`                                                                                                                                              | last season looked at                                                          |
| `auto-download.v1`, queue history                                                                                                                            | series set to download by themselves                                           |
| `iptv.favorites.v2`, `iptv.pins.v1`, `iptv.groupPrefs.v1`, `iptv.countryPrefs.v1`, `iptv.epgmap.v1`, `iptv.stats.v1`, `multiview.*`, `guide.*`, `vod.active` | live TV                                                                        |
| database `harbor-local-library`                                                                                                                              | the local library's list, in WebKit's own encoding: folders need adding again  |
| databases `harbor-custom-artwork`, `harbor-avatar-packs`                                                                                                     | chosen posters and logos, avatar packs                                         |
| `plugin.secret.v1`, `plugins.*` and the plugins folder                                                                                                       | plugins                                                                        |
| `lastfm.v1`, `letterboxd.session.v1`, `publicmetadb.session.v1`                                                                                              | those sign-ins, as far as the account doesn't hold them                        |
| `watchevents.v1.<p>`                                                                                                                                         | the detailed record behind Wrapped; watched marks and dates are on the account |
| `snap.*`                                                                                                                                                     | Continue Watching pictures                                                     |
| `history.view`, `history.flat`, `library.filters.*`, `watchlist.flat`, `detailLayout`, `calendar.filtersOpen`                                                | how a page was last left                                                       |
| `nuvio.*`                                                                                                                                                    | everything of a Nuvio account                                                  |
| database `harbor-parked`, `parked-secrets.v1.<a>`, `sync.parked.*`                                                                                           | what the Mac holds back for another account that used it                       |

## Dropped

`favorites.v1.<p>` and `charfavorites.v1.<p>` (nothing in the released app reads or writes them any
more), `communitybadgepacks.v1` (which community pack a picture came from; the pictures themselves
come along). Everything that is fetched or worked out again: metadata, awards, ranks, artwork, release lists and
picker caches (the prefixes in `src/lib/storage-recovery.ts`), sync bookkeeping (`sync.revs`,
`sync.shadow.*`, `sync.sent`), one-time migration marks, and keys only the TV, phone
and Big Picture layouts used.
