# Harbor on its own ground

Asked for by the owner on 2026-12-30: Harbor looks and works complete without a Stremio sign-in, also
for people who use add-ons such as Torrentio or ElfHosted's. Add-ons stay. A Stremio login stays
possible, as an import, and everybody who has one keeps everything as it is.

Applies to the Mac, iPhone, Android phone, Android TV and Windows (React, `src/`) apps.

## 1. Nobody is pushed to Stremio

- No setup step, start page, empty state or error tells anyone to sign in to Stremio.
- Setup has no Stremio step. The step for a streaming source ends with one quiet line: "Coming from
  Stremio? Bring your library and addons in from Settings."
- The TV opens Home for a profile without a login; its Stremio page is reached from Settings only.
- Continue Watching with nothing in it: "Nothing in progress yet. Press Play on something."
- Picker with nobody to ask: "Harbor has no streaming source to ask yet. Add one to play this."
- Settings: Stremio's page is called "Import from Stremio" and stands last among the account's pages.
- Sharing with the primary profile is about add-ons: the heading is "Addons", the choices are "Share
  with {name}" and "Use its own addons". The stored field stays `shareStremioWith`.
- Words that are about a Stremio account are kept where the profile has one (reordering its collection,
  clearing its history, signing out of it), and where Stremio's link format or name is a fact (credits,
  `stremio://`, the disclaimer, "Classic Stremio" as the name of a layout).
- An add-on that can't be saved in the account (the vault is locked or was never made, no connection)
  is kept on the device, as it already is for profiles with a Stremio login, and goes to the account
  when it can be written. It is never lost, and never shown twice.

## 2. A source is easy to add

Where a source is asked for (setup, and Play without a source), the best-starred source add-ons of the
directory are listed: at most six, each with its logo, name and "Set up" (or "Add" when it has no
options). "Set up" opens the add-on's options page inside the app, as the Addons page does; on the TV
it opens the page that hands over to the phone. Below: "Or paste an addon's link", and "Browse addons".

- From the directory's `top` order: those whose manifest has the resource `stream` and the type
  `movie` or `series`, without the adult ones, without those the profile has.
- While it loads the rest of the page is there and usable. When the directory doesn't answer, or its
  own fallback has nothing, only the link field and "Browse addons" stand there: no error.
- Nothing is named in the code; the list is the directory's.

## 3. Harbor's own title service

Three routes of `service/`, in the format Cinemeta answers in, so the apps' parsers stay as they are:

    GET /titles/catalog/{movie|series}/top.json
    GET /titles/catalog/{movie|series}/top/genre={name}&skip={n}.json     either part may be missing
    GET /titles/catalog/{movie|series}/top/search={words}.json
    GET /titles/meta/{movie|series}/{tt…}.json                            { "meta": {…} } or { "meta": null }
    GET /titles/art/{poster|background|logo}/{tt…}                        302 to TMDB's picture, or 404

Ids are always IMDb's. A list page has 100 titles. Episodes come from TheTVDB in aired order, which is
the numbering Cinemeta, the add-ons and everybody's saved places use.

The apps ask it first and Cinemeta after it:

- Only for Harbor's own questions (browsing, search, a title's details, scores, the calendar, …). An
  installed Cinemeta add-on's own rows still come from Cinemeta.
- Cinemeta is asked for this one question when the service answers other than 200, takes longer than
  5 seconds, answers `meta: null`, or gives an empty list for a first page (no `skip`). An empty later
  page is the end of the list.
- After an answer other than 200, or none in time, the service is left alone for ten minutes, for the
  app's run. A `null` or an empty list doesn't count as a failure.
- One question goes the other way round, Cinemeta first and the service when it fails: the score on a
  single card. A screen of cards asks one each, and the service's free requests are shared (see below).
- One helper in each app does this; no call site has its own fallback.
- `Cinemeta` as an id (what is protected, what is left out of a list of add-ons) stays what it is.
- The setting `cinemetaEnabled` keeps its key and meaning; its label is "Use Harbor for title details".

Pictures known only by an IMDb id still come from metahub first, because every picture asked of the
service costs one of its 100,000 free requests a day, which sign-in and sync share. When metahub
doesn't give `…/{kind}/{size}/{tt}/img`, the picture loader asks `/titles/art/{kind}/{tt}` once.

Subtitles: when the OpenSubtitles address fails (not: finds nothing), the sources that need no key and
otherwise only answer a search by hand are asked too. A full replacement needs an OpenSubtitles.com key
of Harbor's own; that is the owner's to get.

## Words

New texts are in `macos/Harbor/Strings/own.json` with all translations, under the English key. The React
app gets the same keys in its locale files. No other wording for the same thing.

## Not part of this

The legal questions, Kitsu's anime details (`anime-kitsu.strem.fun`), the directory itself, releases.
