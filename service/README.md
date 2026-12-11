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
(refresh tokens still work).

## Test

```sh
npx wrangler d1 execute harbor-service --local --file schema.sql
npx wrangler dev --port 8788 --var TOKEN_KEY:local-test-key &
node test/protocol.mjs                              # BASE=https://... runs it against a deployment
```

## Reading reports

```sh
npx wrangler d1 execute harbor-service --remote --command "SELECT id, kind, at, body FROM reports ORDER BY id DESC LIMIT 20"
```

## IMDb ratings

`/api/imdb/title/<tt>` and `/api/imdb/episodes/<tt>` read static files built from IMDb's published
dataset files (`title.ratings.tsv.gz`, `title.episode.tsv.gz` from datasets.imdbws.com). They are not
committed. To refresh the numbers (IMDb updates the files daily; monthly is plenty):

    curl -O https://datasets.imdbws.com/title.ratings.tsv.gz && curl -O https://datasets.imdbws.com/title.episode.tsv.gz
    gunzip -f title.*.tsv.gz
    node scripts/build-imdb.mjs title.ratings.tsv title.episode.tsv
    npx wrangler deploy

`/api/imdb/parental/<tt>` answers with no categories: IMDb publishes no parents' guide data, so the
app uses Common Sense Media for it. Open question: IMDb's dataset terms allow personal,
non-commercial use only.
