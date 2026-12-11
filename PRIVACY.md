# Privacy Policy

Effective 12 December 2026. This covers **Harbor Mac** and **Harbor TV**, the apps published at
<https://github.com/Xhadou/Harbor>.

## The short version

- Harbor has no ads, no analytics and no tracking, and we never sell data.
- Almost everything stays on your device: your profiles, settings, watch progress and library.
- Data leaves your device only when you use a feature that needs it. Each one is listed below, with
  what is sent and who receives it.

## Who we are

Harbor Mac and Harbor TV are maintained by the individual developer behind
<https://github.com/Xhadou/Harbor> ("we"). They are an independent fork of Harbor. They are not
made by, or endorsed by, Stremio, Trakt, Simkl, MyAnimeList, AniList, TMDB or the original Harbor
project.

## What stays on your device

- Your profiles, settings, watch progress, library marks and preferences.
- A profile's parent PIN, kept as a one-way hash rather than the PIN itself. It is a convenience
  lock for a household, not strong security.
- Sign-in tokens for the services you connect. On the Mac they are kept in the macOS Keychain; on
  the TV, in the app's private storage.

Uninstalling the app removes this data from the device.

## What is sent, and to whom

**Services you connect.** When you connect one, you sign in on that service's own page. Harbor
never sees your password. After that, Harbor reads your lists from it and, when you watch,
sends what is needed to keep it up to date: the title, the episode and how far you got.

- Stremio account: your library, add-ons and watch state.
- Trakt, Simkl, MyAnimeList and AniList: your lists and what you watch.
- Others you set up in Settings, such as Nuvio or Last.fm.

**Harbor account and sync (optional).** Signing in to a Harbor account lets your profiles follow
you between a Mac and a TV. Two services take part:

- The **Harbor community service** at harborcommunity.site, run by the original Harbor project and
  not by us, holds the account and the profile list. The profile list is readable by that service:
  each profile's name, chosen picture, whether it is a kids profile, and a kids profile's age
  setting and daily limit.
- **Our own sync service**, hosted on Cloudflare, stores the rest of your profile as sealed
  documents: settings, sign-ins, library, watch history and a parent PIN hash. They are encrypted
  with a key held only by your devices, so we cannot read them. The service sees your account's
  identifier, the size and timing of updates, and the addresses of requests. Cloudflare processes
  these requests on our behalf.

**Catalogues, artwork and ratings.** To show titles, Harbor asks services such as Cinemeta, TMDB,
OMDb, MDBList, TVDB and Kitsu about the titles you browse. If you enter your own key for one of
them, it is sent to that service only.

**Add-ons and streaming sources you choose.** Add-ons are run by third parties. They see the
titles you open and your internet address. Debrid or similar services you configure see what you
ask them for. On the Mac, torrents are off unless you turn them on; when they are on, other
people in the swarm can see your internet address. The TV app does not use torrents.

**Trailers.** Trailers are played from YouTube, which can see your internet address.

**Updates.** The apps ask GitHub whether a newer release exists, so GitHub sees your internet
address.

**Feedback and themes.** If you submit the rating prompt, the app sends its version, build and
your rating, with no account or device identifier. Browsing the theme store or reading
announcements asks the Harbor community service for files, and it sees your internet address.

Each service above has its own privacy policy for what it does with data it receives.

## Children

Kids profiles are a parental control inside the app: a restricted set of titles, a daily limit
and a parent PIN to leave. Harbor does not ask a child for personal information, and a kids
profile holds only a name, a picture, an age setting and a limit. Harbor accounts and the
services you connect are meant for adults.

## Your choices

- Disconnect any service in Settings. Signing out of Harbor sets synced profiles aside on the
  device; they come back if you sign in again.
- Switch off optional features you do not want, such as torrents or sync.
- To have the sealed documents on our sync service deleted, open an issue at
  <https://github.com/Xhadou/Harbor/issues> and give your account's name. Do not post passwords,
  tokens or other private details; ask there for a private way to send what is needed. For
  your Harbor account and profile list, ask the Harbor community service. For Stremio, Trakt,
  Simkl, MyAnimeList or AniList data, use those services.

## Changes

If this policy changes, the new version is published here with its date. The history is in the
repository.

## Contact

<https://github.com/Xhadou/Harbor/issues>
