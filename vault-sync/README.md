> **Legacy.** This Worker only serves the already-released apps (Mac 1.0.31 and earlier, TV 0.9.1 and
> earlier), which sign in to Harbor's old community server and use this Worker for their sealed
> sections. The apps built from this source use `service/` instead. Delete the deployed Worker once
> those releases are no longer in use.

# harbor-vault-sync

Stores the Harbor sections that upstream's sync server does not know (the account vault,
its sealed per-profile documents, device links and the device list). Same protocol as
Harbor's `/sync/v1/state` and `/sync/v1/push`, so the apps reuse their sync code. Every
request carries the Harbor sign-in token, which this Worker checks against Harbor's
`identity/api/me`: there is no account here of its own and it never sees a password.
The documents it keeps are sealed with the account's vault key, which it never holds.

## Deploy

```sh
cd vault-sync
npx wrangler login                       # once
npx wrangler d1 create harbor-vault-sync # put the printed database_id in wrangler.toml
npx wrangler d1 execute harbor-vault-sync --remote --file schema.sql
npx wrangler deploy
```

The apps reach it at the URL `wrangler deploy` prints (`HARBOR_VAULT_SYNC_BASE` in
`src/lib/config/endpoints.ts`, `OWN_SYNC` in `android-tv/.../Profiles.kt`).

## Local

```sh
npx wrangler d1 execute harbor-vault-sync --local --file schema.sql
npx wrangler dev
```

## Test

```sh
node test/fake-harbor.mjs &   # a stand-in for Harbor's identity/api/me on :8799
npx wrangler d1 execute harbor-vault-sync --local --file schema.sql
npx wrangler dev --port 8787 --var HARBOR_API:http://127.0.0.1:8799/themes/api &
node test/protocol.mjs
```
