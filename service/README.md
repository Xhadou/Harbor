# harbor-service

Harbor's own account and sync service, a Cloudflare Worker with a D1 database. The Mac and TV
apps use it for Harbor sign-in, profile sync, bug reports and a few launch-time files.

- Accounts: username and password (the apps send a value derived from the password, never the
  password; PBKDF2 here), a recovery code shown once, short-lived signed
  access tokens and rotating refresh tokens kept per device. Same paths and answers the apps
  used before, so they only needed a new address (`/identity/api/*`, `/auth/*`, with or without
  a `/themes/api` prefix).
- Deleting an account: `POST /auth/delete-account`, signed in, with the same password proof as a
  sign-in. A wrong password is 403 `bad_credentials`, not 401, so an app does not take it for an
  ended session. Everything stored for the account goes in one batch (`src/removal.ts`, which the
  operator's `delete` uses too), and an access token still in its hour stops working with it. Deploy
  the service before releasing an app with the button: an older one answers 404.
- Sync: `/sync/v1/state` and `/sync/v1/push`, every section the apps know
  (`src/lib/profile-sync/types.ts`). Most documents are sealed by the apps before they arrive.
- `/v1/reports` (bug reports, attachments are not kept), `/v1/feedback`,
  `/announcements.json`, `/curated-logos.json` (edit `src/content.ts` to publish).
- `relay/` is the public Watch Together relay: the app's own relay Worker with its search
  proxy switched off.

## Deploy

```sh
cd service
pnpm install
npx wrangler login                                  # once
npx wrangler d1 create harbor-service               # put the id in wrangler.toml
npx wrangler d1 execute harbor-service --remote --file schema.sql
openssl rand -base64 48 | npx wrangler secret put TOKEN_KEY
npx wrangler deploy
cd relay && npx wrangler deploy
```

`TOKEN_KEY` is required: it signs access tokens (changing it signs everyone out of their current
access token; refresh tokens still work). Without it the service answers 500
`{"error":"server_misconfigured"}` (and the log says so once) to every call that has to sign or check
a token, so a missing key is never mistaken for a signed-out device:

- sign-up, sign-in and account recovery (no account or session is created);
- token renewal (`/identity/api/token/refresh`; the session is left as it was);
- logout (`/auth/logout`; it used to answer `ok` without ending anything);
- account lookups (`/identity/api/me`) and every call that needs a signed-in account (sync, social,
  change password), which used to answer 401.

Calls that need no token (`/health`, the launch-time files, public profile pages, read as a signed-out visitor) work without it.

### Updating a database that is already deployed

`schema.sql` is for a new database. Changes after that come as idempotent files in `migrations/`
(each safe to run twice); apply the new ones once, by hand, after reviewing them:

```sh
npx wrangler d1 execute harbor-service --remote --file migrations/0001_notifications_entity_index.sql
```

`0001` adds the index that unfriending and answering a request need to find their notifications
without reading the whole table. `0002` adds `handovers`, where a TV asks a phone for text or a
sign-in (`/tv`, `src/handover.ts`). `0003` adds `changes`, a mark per account that every write
raises; **run it before the code that uses it goes online**, which writes to it with every document.

`GET /sync/v1/state` answers with that mark as `changes`. Asked with `?since=<changes>` it answers
`{ "changes": …, "unchanged": true }` and no `docs` where nothing was written meanwhile, and as
always otherwise. A new document's revision starts from the mark, so a document that was cleared and
comes back never has a revision it had before.

A TV is signed in to Harbor the same way (ask `setup`). The apps answer with a session of its own from
`POST /identity/api/session`, which needs an access token and that session's refresh secret and gives
at most ten an hour for an account; the page answers with the username and password, sealed to the TV.
`test/tv-setup-vector.json` is one such answer with fixed throwaway keys, for the apps' tests.

A handover's code is eight characters from the same 32 as every Harbor code (40 bits), shown as
`XXXX-XXXX`, and travels only in the address's fragment. Anyone holding a session's id can read
its ask and the mac over it, this service included, so the mac's key starts from the code
stretched with PBKDF2-HMAC-SHA256, 100,000 rounds, salted with the TV's public key for that
session (the id is given after the TV signs): trying every code takes far longer than the ten
minutes a session lives. The answer is sealed with ECDH between the TV's key and the phone's, the
id and code mixed into its key, and bound to the id and both public keys. A MyAnimeList sign-in
is the one answer that passes through here readable: MyAnimeList's token endpoint answers only a
server, so the service exchanges the code and hands the tokens to the phone page, which seals
them; nothing is kept. AniList's token goes from AniList to the phone without passing through
here. A TV opens a session for every asking page, phone used or not, so each address may open 60
an hour.

A TV signing in to MyAnimeList through a phone needs the fork's MyAnimeList client id
(`npx wrangler secret put MAL_CLIENT_ID`) and `<service address>/tv/oauth/mal/callback` among that
app's redirect addresses. AniList sends the token back to the redirect address its app has
registered, which must be `<service address>/tv/oauth/anilist/callback`; `ANILIST_CLIENT_ID` names
that app when it is not the Mac's.

## Test

`node test/run.mjs` runs every suite, each on a fresh local server and database (its header says how to
add one); GitHub does the same after a change here. By hand, one at a time:

```sh
npx wrangler d1 execute harbor-service --local --file schema.sql
npx wrangler dev --port 8788 --var TOKEN_KEY:local-test-key &
node test/protocol.mjs                              # BASE=https://... runs it against a deployment
node test/handover.mjs                              # start wrangler dev with --var MAL_CLIENT_ID:test-client; fresh database each run
```

To also check sign-up without a signing key, start a second local server on the same database
without `--var TOKEN_KEY` (for example `--port 8789 --inspector-port 9330`) and run
`BASE_NO_KEY=http://127.0.0.1:8789 node test/protocol.mjs`. Sign-ups are limited to 10 an hour per
address, so run the suite on a fresh local database (`--persist-to <dir>`) each time.

Optional switches let the suite check things it cannot do through the API (the header of
`test/protocol.mjs` lists them all; `ADMIN_KEY=<value of --var ADMIN_KEY:...>` also runs the moderation
checks). Start the server with `--var COUNT_QUERIES:1` (exactly `1`, test only, never in `wrangler.toml`)
and every answer carries `X-Harbor-Queries`, the number of D1 queries it cost: each run, first, all or
raw call counts one and each statement of a batch counts one, which is how the 50-a-request limit on the
free plan counts (the suite holds the friends, requests, search and poll answers to a handful). Run
the suite with `LOCAL_DB_DIR=<the --persist-to directory>` and it seeds 40 friends and 40 requests
straight into that local database, and checks the active poll keeps the account online and a plain
one does not. Without them those checks are skipped. Never set `COUNT_QUERIES` or `LOCAL_DB_DIR`
against a deployment.

`test/outbound.mjs` checks what the service answers when another server hangs or fails, playing those
servers itself on this machine. `TEST_UPSTREAM` is for that test only (never in `wrangler.toml`) and is
ignored unless it is an address on `127.0.0.1`. `test/limits.mjs` waits for a fresh minute between
checks, so it takes a few minutes. `test/log.mjs` and `test/backup.mjs` start what they need themselves.

## Friends and the poll

The friends list, the requests list and people search each read their rows in a fixed number of
queries however many people there are, and never read anyone's picture (a card only says whether
there is one and links to `/social/avatar/<name>`). `GET /social/me/poll` answers
`{notifications, unread, pending}`, the bodies of `/social/me/notifications` and
`/social/friends/pending` together in one call. With `?active=1`, which an app sends only while its
window is focused and visible, it also marks the account as seen so friends do not show it offline;
a poll without it (a hidden app) fetches the same answer and leaves presence alone. The two older routes still answer for apps already out. Every 429 carries
`Retry-After` in seconds. People search finds a private profile only for its owner and its friends,
and a hidden account only for itself.

## Limits on the public lookups

`/api/tvdb/*`, `/api/imdb/*`, `/api/simkl/ratings` and `/rank/*` need no sign-in, so each address gets
an allowance a minute (400, 1200, 240 and 60), counted by Cloudflare's rate limiting binding rather
than in the database (`src/limits.ts`; the numbers and their reasons are in `wrangler.toml`). An IPv6
address counts by its /64, which is one home. Past the allowance the answer is the usual 429
`rate_limited` with `Retry-After`, and the apps show no score or picture. Counts are approximate and
kept separately in each Cloudflare location. A setup without the `[[ratelimits]]` blocks limits nothing.

## When another server hangs or fails

Every call to another server goes through `ask` in `src/outbound.ts`, which limits the whole answer,
body included: 8 s for TheTVDB, 5 s for Simkl, 20 s for MyAnimeList's token exchange (its code works
once, so it gets longer) and 8 s for the MyAnimeList name. A TheTVDB or Simkl request that makes
several calls has 12 s for them all, because the React app stops waiting for pictures after 15.

When TheTVDB doesn't answer in time or answers with an error, `/api/tvdb/images` and
`/api/tvdb/artwork` answer 502 `tvdb_unavailable`. If only a later page of pictures failed, they answer
with the pictures so far. Neither is cached; a 404 is kept for six hours as "nothing there".
`/api/tvdb/v4/...` passes TheTVDB's own error status on and answers 502 when there is no answer in time.

A Simkl failure shows the last known score, or none, and is not stored, so the title is asked again. A
request may name 120 titles and looks up at most six that are not known yet, from 400 lookups a day for
everyone. That is 13 database queries at most, and two, with nothing written, once the day's lookups
are used.

A MyAnimeList exchange that fails shows the phone the usual "didn't sign you in" page, and the same
code on the TV can be used to try again. The phone page itself gives up on this service or AniList
after 15 s.

## Reading reports

```sh
npx wrangler d1 execute harbor-service --remote --command "SELECT id, kind, at, body FROM reports ORDER BY id DESC LIMIT 20"
```

## Logs and response times

Every request writes one JSON line (`src/log.ts`): route template, method, status, `ms` and the error
code. Unexpected errors, the daily cleanup and a missing `TOKEN_KEY` use the same logger. Workers Logs
keeps them seven days (free plan: 0.5 GB a day). Never call `console` directly: Cloudflare stores each
console line with the URL of the request it was written in, and paths here hold usernames and ids, so
`log()` writes from a call that has no URL. For the same reason invocation logs and traces stay off. A
new route goes in the lists in `src/log.ts`, or it is logged as `other`. Response times per route
(count, p50, p95, p99, errors), with a token that has only Workers Observability Read:

    CLOUDFLARE_ACCOUNT_ID=<id> CLOUDFLARE_API_TOKEN=<token> node scripts/latency.mjs [hours]

`ms` runs up to the last database or network answer, because a Worker's clock stands still while it
computes; a route that waits for nothing reads 0.

## Backups

`scripts/backup.mjs` copies the database to a private folder on the operator's Mac
(`~/Library/Application Support/Harbor Service Backups`, or `HARBOR_BACKUP_DIR`), for the day the
Cloudflare account is lost or damage is noticed after Time Travel's 7 days (free plan). It keeps 14
daily and 8 weekly copies, and deletes old ones only after a new one was loaded and checked.

    node scripts/backup.mjs               # one backup now
    scripts/backup-schedule.sh install    # every day; also: status, uninstall

Run `install` from the main checkout, signed in to Wrangler, and again after a Node update. The
database answers nothing else while an export runs. A failure shows a notification; the log is
`~/Library/Logs/harbor-service-backup.log`. Old copies stay for as long as backups fail or are
switched off, so then delete them by hand: PRIVACY.md must say how long they are kept.

A new table must be added to `KEEP` or `SKIP` in `scripts/backup-lib.mjs`, or the backup fails.
Rows of rebuildable and short-lived tables are not kept, nor are sessions: after a restore everyone
signs in again. The copies must never go into a repository, a workflow or a synced folder.

After Time Travel put the database back, or after service code from before `changes` was online
again, run `scripts/new-revisions.sql` (it says why).

To restore, follow the steps at the top of `scripts/restore.mjs`. Do not use `wrangler d1 execute
--file` on a copy: D1 refuses its long rows. Accounts deleted since the copy was made come back with
it and have to be deleted again.

A backup saves the data, not the address. The released apps have the service's and the relay's
`workers.dev` addresses written in, and a new Cloudflare account gets another name, so installed apps
reach a service restored there only once they are updated.

## People rankings

The People page reads `/rank/manifest.json` and `/rank/<source>-<department>-all.json` (public,
cached an hour), kept in the `rank_lists` table. `.github/workflows/rankings-refresh.yml` rebuilds
them every Monday with `scripts/refresh-rankings.mjs`: TMDB's popular and trending people, split
into Acting, Directing, Production and Writing (100 each), plus a consensus of the two, with each
person's movement against the previous week. `PUT /admin/rankings` stores them (`ADMIN_KEY`; an
empty text removes a list). The job needs the repository secrets `SERVICE_ADMIN_KEY` and
`TMDB_API_KEY`. The old Harbor Rank, Rising Stars, Contenders and country lists are not built: they
needed award and rating data we do not have, so the manifest does not name them and the app does
not show them. To run by hand:

    BASE=https://<service> ADMIN_KEY=<key> TMDB_KEY=<key> node scripts/refresh-rankings.mjs

A run that finds too little data stops without replacing anything. Lists are only ever people TMDB
already publishes (a name, a picture path and known-for titles).

## IMDb ratings

`/api/imdb/title/<tt>` and `/api/imdb/episodes/<tt>` read pieces built from IMDb's published dataset
files (datasets.imdbws.com) and kept in the `imdb_shards` table. `.github/workflows/imdb-refresh.yml`
refreshes them every Monday by running `scripts/refresh-imdb.mjs`, which downloads the files, rebuilds
the pieces and uploads them to `PUT /admin/imdb`. That endpoint needs the `ADMIN_KEY` Worker secret;
the same value is the repository secret `SERVICE_ADMIN_KEY`. `GET /api/imdb/status` shows when the
data was last refreshed. To refresh by hand:

    BASE=https://<service> ADMIN_KEY=<key> node scripts/refresh-imdb.mjs

A refresh that finds too little data stops without replacing anything. `/api/imdb/parental/<tt>`
answers with no categories: IMDb publishes no parents' guide data, so the app uses Common Sense Media
for it. Open question: IMDb's dataset terms allow personal, non-commercial use only.

## Films and shows

`/titles/*` answers in Cinemeta's format, so the apps read both with the same code: lists
(`/titles/catalog/{movie|series}/top.json`, with `genre=`, `skip=` or `search=`), a title's page
(`/titles/meta/{movie|series}/<tt>.json`) and its pictures (`/titles/art/{poster|background|logo}/<tt>`,
a redirect to TMDB's). Lists come from the `rank_lists` table, search and details from TMDB, episodes
from TheTVDB. The apps ask here first and Cinemeta when this doesn't answer, so anything that isn't
whole is an error, and `{"meta":null}` means "ask Cinemeta".

It needs the `TMDB_KEY` secret (`wrangler secret put TMDB_KEY`) beside `TVDB_KEY`; without it every
answer is 503 and the apps go on with Cinemeta. `.github/workflows/titles-refresh.yml` rebuilds the
lists every day with `scripts/refresh-titles.mjs` (secrets `SERVICE_ADMIN_KEY` and `TMDB_API_KEY`).
The first run after a deploy is by hand:

    BASE=https://<service> ADMIN_KEY=<key> TMDB_KEY=<key> node scripts/refresh-titles.mjs

A run that finds too little stops without replacing anything.

Two more Workers make it quick:

- **`near/`** (`harbor-near`) makes the calls to TMDB and TheTVDB. A title takes several, each waiting
  for the one before, so it is placed beside those servers (`src/near.ts`): from Delhi a call takes a
  second, from there 25 ms. Only the service's binding reaches it, and it holds no keys. Without it
  the service makes the calls itself.
- **`pages/`** (`harbor-titles.pages.dev`) is where the apps ask first. Cloudflare answers pages.dev
  near the person, while our workers.dev address is answered from Marseille even in Delhi. It passes
  on only the public lookups listed in `pages/forward.ts` (`/titles/*`, `/rank/*`, IMDb ratings and
  TheTVDB reads, never accounts or sync) and keeps what is the same for everybody; an answer past its
  time is still given for three days (TheTVDB: six hours) while a new one is fetched behind it. When it can't be reached the apps ask
  the service's own address, and Cinemeta after that. Its requests count towards the same daily limit.

Deploy them in this order, since each needs the one before:

    npx wrangler deploy -c near/wrangler.toml
    npx wrangler deploy
    cd pages && npx wrangler pages deploy --branch main

The Pages project is made once, with
`npx wrangler pages project create harbor-titles --production-branch main --force` (without `--force`
wrangler makes a Worker of it, which is a workers.dev address again). If the name turns out to be
taken, the apps' address has to change too: `harborTitles` (Swift), `HARBOR_TITLES` (Kotlin) and
`HARBOR_TITLES_BASE` (TypeScript).

## Sending a collection to a friend

`POST /social/collections/send {handle, collection}` (friends only, 30 a day, 10 a day per friend,
at most 100 titles and 64 KB; name and description go through the word list, pictures only from
the allowed artwork hosts) stores a copy in `shares` and notifies the receiver. The receiver reads
it with `GET /social/collections/share/:id` and removes it with `POST .../:id/discard` (after
saving a copy on their device, or to decline). The sender cannot read it back.

## Moderation

Usernames and profile text are checked against a built-in list (`src/moderation.ts`); words are
added or removed without a deploy with `PUT /admin/blocked` `{"add":[...],"remove":[...]}`. Anyone
signed in can report a profile (`POST /social/report`); reports are rows in `reports` with kind
`profile`. All admin calls send `Authorization: Bearer <ADMIN_KEY>`:

- `GET /admin/reports?status=open` lists reports (with a snapshot of the profile when it was reported).
- `POST /admin/profile {"handle","action"}` where action is `hide`, `unhide`, `reset` (clears name,
  text, picture, status, activity), `rename` (gives the account a new generated username) or
  `delete` (removes the account and everything stored for it), or `dismiss` (closes the report).
  The owner gets a notification for hide, reset and rename.
- A hidden account reaches no one: its friend requests and collections are refused as if the person
  did not exist, a request it sent earlier cannot be accepted (and it cannot accept one), and its
  notifications, picture and place in friend lists and counts are left out for everyone else until
  it is unhidden. It still sees its own page, but its picture is not served to anyone (the picture
  route is public) until then, so its own page and search card carry no picture link (the picture
  stays stored and comes back when it is unhidden). Every route that takes a username (page and its lists, friend
  request, remove, report, sending a collection, picture, search) answers a hidden one exactly like
  a name nobody has (404 `not_found`, or nothing found in search), so a hidden username cannot be told from a free one. A
  friend who is hidden cannot be removed until they are unhidden; the friendship is left as it is.
- A notice that names a person ("<name> sent you a friend request", "... accepted your friend
  request", "... sent you a collection: <name>") is worded when it is read, from that person's
  current alias (or username), so a rename, reset or a changed display name shows at once and the
  old name is not shown again. Notices without a person (the operator's) keep their stored text.
- A daily job (`src/cleanup.ts`, cron in `wrangler.toml`) deletes profile reports 30 days after they
  were sent if they were dealt with or dismissed, and 90 days after if nobody looked at them. Bug
  reports and rating-prompt answers go after 90 days. Collections sent to a friend (`shares`) and
  their notices go after 30 days. `POST /admin/cleanup` runs it on demand.
