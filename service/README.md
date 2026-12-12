# harbor-service

Harbor's own account and sync service, a Cloudflare Worker with a D1 database. The Mac and TV
apps use it for Harbor sign-in, profile sync, bug reports and a few launch-time files.

- Accounts: username and password (PBKDF2), a recovery code shown once, short-lived signed
  access tokens and rotating refresh tokens kept per device. Same paths and answers the apps
  used before, so they only needed a new address (`/identity/api/*`, `/auth/*`, with or without
  a `/themes/api` prefix).
- Sync: `/sync/v1/state` and `/sync/v1/push`, every section the apps know
  (`src/lib/profile-sync/types.ts`). Most documents are sealed by the apps before they arrive.
- `/v1/reports` (bug reports, attachments are not kept), `/v1/feedback`,
  `/announcements.json`, `/curated-logos.json` (edit `src/content.ts` to publish).
- `relay/` is the public Watch Together relay: the app's own relay Worker with its search
  proxy switched off.

## Deploy

```sh
cd service
npx wrangler login                                  # once
npx wrangler d1 create harbor-service               # put the id in wrangler.toml
npx wrangler d1 execute harbor-service --remote --file schema.sql
openssl rand -base64 48 | npx wrangler secret put TOKEN_KEY
npx wrangler deploy
cd relay && npx wrangler deploy
```

`TOKEN_KEY` signs access tokens; changing it signs everyone out of their current access token
(refresh tokens still work). Without it every sign-in call answers 500 `{"error":"server_misconfigured"}`
(and the log says so once) without creating accounts or sessions.

## Test

```sh
npx wrangler d1 execute harbor-service --local --file schema.sql
npx wrangler dev --port 8788 --var TOKEN_KEY:local-test-key &
node test/protocol.mjs                              # BASE=https://... runs it against a deployment
```

To also check sign-up without a signing key, start a second local server on the same database
without `--var TOKEN_KEY` (for example `--port 8789 --inspector-port 9330`) and run
`BASE_NO_KEY=http://127.0.0.1:8789 node test/protocol.mjs`. Sign-ups are limited to 10 an hour per
address, so run the suite on a fresh local database (`--persist-to <dir>`) each time.

## Reading reports

```sh
npx wrangler d1 execute harbor-service --remote --command "SELECT id, kind, at, body FROM reports ORDER BY id DESC LIMIT 20"
```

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
- A daily job (`src/cleanup.ts`, cron in `wrangler.toml`) deletes profile reports 30 days after they
  were sent if they were dealt with or dismissed, and 90 days after if nobody looked at them. Bug
  reports and rating-prompt answers go after 90 days. Collections sent to a friend (`shares`) and
  their notices go after 30 days. `POST /admin/cleanup` runs it on demand.
