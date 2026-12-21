import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

// Each profile's sign-ins ride in its vault with newest-wins: a token refreshed or a service
// disconnected on one device must reach the others, and an older copy must never come back.
// A profile other than the primary uses the primary's connection or its own, by choice.

const NEWER = Date.UTC(2027, 0, 1);

function fixture(active = "me") {
  const secrets = new Map<string, string>();
  const local = new Map<string, string>();
  const events: string[] = [];
  let loaded = true;
  let listener: ((key: string, value: string | null) => void) | null = null;
  const set = (key: string, value: string | null) => {
    if (value == null) secrets.delete(key);
    else secrets.set(key, value);
    listener?.(key, value);
  };
  const roster = [
    { id: "me", name: "Main", isPrimary: true, createdAt: 0 },
    { id: "kid", name: "Kid", isPrimary: false, createdAt: 0 },
    { id: "new", name: "New", isPrimary: false, createdAt: NEWER },
    { id: "child", name: "Child", isPrimary: false, createdAt: NEWER, kid: { age: 7 } },
  ];
  const state = { active };
  const mocks: Record<string, unknown> = {
    "@/lib/active-profile-id": { activeProfileId: () => state.active },
    "@/lib/profile-sync/roster-store": { readLocalRoster: () => roster },
    "@/lib/secret-store": {
      SECRETS_READY: "harbor:secrets-ready",
      getSecret: (k: string) => secrets.get(k) ?? null,
      setSecret: set,
      secretsLoaded: () => loaded,
      subscribeSecretChanges: (fn: (key: string, value: string | null) => void) => {
        listener = fn;
        return () => (listener = null);
      },
    },
  };
  const output = ts.transpileModule(
    readFileSync("src/lib/profile-sync/account-signins.ts", "utf8"),
    {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
    },
  ).outputText;
  const api: any = {};
  new Function("require", "exports", "window", "localStorage", output)(
    (name: string) => {
      assert.ok(name in mocks, `Unexpected dependency ${name}`);
      return mocks[name];
    },
    api,
    {
      dispatchEvent: (e: Event) => events.push(e.type),
      addEventListener: () => {},
    },
    {
      getItem: (k: string) => local.get(k) ?? null,
      setItem: (k: string, v: string) => local.set(k, v),
    },
  );
  return {
    api,
    secrets,
    local,
    events,
    set,
    state,
    unload: () => (loaded = false),
  };
}

test("a child takes the primary's API keys until someone chooses, and never its sign-ins", () => {
  const f = fixture();
  let own = false;
  f.api.registerCredentialItems(["tmdbKey"], (p: string) => p === "child" && own);
  const source = (item: string) => f.api.sourceOf("child", item);
  // Written down as a new profile's first answer, by a build before this rule.
  f.local.set(
    "harbor.credential-sources.v1",
    JSON.stringify({ child: { tmdbKey: { t: 2, v: "own" } } }),
  );
  assert.equal(source("tmdbKey"), "primary");
  assert.equal(source("harbor.trakt.session.v1"), "own");
  assert.deepEqual(f.api.sourcesFor("child").tmdbKey, { t: 3, v: "primary" });

  f.api.setSource("child", "tmdbKey", "own");
  assert.equal(source("tmdbKey"), "own");

  f.local.clear();
  own = true;
  assert.equal(source("tmdbKey"), "own", "a key it already holds stays its own");
});

const TRAKT = "harbor.trakt.session.v1";
const ME = `${TRAKT}.me`;
const KID = `${TRAKT}.kid`;

test("nothing ever held is left out", () => {
  const f = fixture();
  assert.equal(f.api.buildSignins("me", 1000), undefined);
});

test("a sign-in is sent with when it changed, and keeps that time until it changes again", () => {
  const f = fixture();
  f.secrets.set(ME, "a");
  assert.deepEqual(f.api.buildSignins("me", 1000), { [TRAKT]: { t: 1000, v: "a" } });
  assert.deepEqual(f.api.buildSignins("me", 2000), { [TRAKT]: { t: 1000, v: "a" } });
  f.secrets.set(ME, "b");
  assert.deepEqual(f.api.buildSignins("me", 3000), { [TRAKT]: { t: 3000, v: "b" } });
});

test("each profile's sign-ins are its own", () => {
  const f = fixture();
  f.secrets.set(ME, "main");
  f.secrets.set(KID, "kid's");
  assert.deepEqual(f.api.buildSignins("me", 1000), { [TRAKT]: { t: 1000, v: "main" } });
  assert.deepEqual(f.api.buildSignins("kid", 1000), { [TRAKT]: { t: 1000, v: "kid's" } });
  f.api.applySignins("kid", { [TRAKT]: { t: 5000, v: "kid's new" } });
  assert.equal(f.secrets.get(ME), "main");
  assert.equal(f.secrets.get(KID), "kid's new");
});

test("a newer one from another device replaces this one; an older one doesn't", () => {
  const f = fixture();
  f.secrets.set(ME, "mine");
  f.api.buildSignins("me", 2000);
  assert.equal(f.api.applySignins("me", { [TRAKT]: { t: 1000, v: "old" } }), false);
  assert.equal(f.secrets.get(ME), "mine");
  assert.equal(f.api.applySignins("me", { [TRAKT]: { t: 3000, v: "refreshed" } }), true);
  assert.equal(f.secrets.get(ME), "refreshed");
  assert.deepEqual(f.events, ["harbor:secrets-ready"]);
  // It keeps the other device's time, so it isn't sent back as a newer change.
  assert.deepEqual(f.api.buildSignins("me", 9000), { [TRAKT]: { t: 3000, v: "refreshed" } });
});

test("a disconnect travels and stays: the old connection doesn't come back", () => {
  const f = fixture();
  f.secrets.set(ME, "connected");
  f.api.buildSignins("me", 1000);
  f.api.applySignins("me", { [TRAKT]: { t: 2000, v: null } });
  assert.equal(f.secrets.has(ME), false);
  assert.deepEqual(f.api.buildSignins("me", 3000), { [TRAKT]: { t: 2000, v: null } });
  assert.equal(f.api.applySignins("me", { [TRAKT]: { t: 1000, v: "connected" } }), false);
  assert.equal(f.secrets.has(ME), false);
});

test("a change made here is stamped at once and asks for a reseal; one taken from elsewhere isn't", () => {
  const f = fixture();
  let reseals = 0;
  f.api.startSigninTriggers(() => reseals++);
  f.set(ME, "connected");
  assert.equal(reseals, 1);
  f.api.applySignins("me", { [TRAKT]: { t: Date.now() + 60_000, v: "theirs" } });
  assert.equal(reseals, 1);
});

test("keys that aren't sign-ins, and old device-wide copies, don't ask for a reseal", () => {
  const f = fixture();
  let reseals = 0;
  f.api.startSigninTriggers(() => reseals++);
  f.set("harbor.auth.me", "x");
  f.set(TRAKT, "device-wide");
  assert.equal(reseals, 0);
  assert.equal(f.api.applySignins("me", { "harbor.auth.me": { t: 5, v: "y" } }), false);
});

test("a refused connection is cleared here only: it isn't sent as a disconnect, and a newer one replaces it", () => {
  const f = fixture();
  let reseals = 0;
  f.api.startSigninTriggers(() => reseals++);
  f.secrets.set(ME, "spent");
  f.api.buildSignins("me", 1000);
  f.api.expireQuietly(() => f.set(ME, null));
  assert.equal(reseals, 0);
  assert.deepEqual(f.api.buildSignins("me", 5000), { [TRAKT]: { t: 1000, v: null } });
  assert.equal(f.api.applySignins("me", { [TRAKT]: { t: 2000, v: "live" } }), true);
  assert.equal(f.secrets.get(ME), "live");
});

test("an older profile uses the primary's connection, a newer one its own, until either chooses", () => {
  const f = fixture("kid");
  f.secrets.set(ME, "main");
  assert.equal(f.api.readProfileSecret(TRAKT), "main");
  f.state.active = "new";
  assert.equal(f.api.readProfileSecret(TRAKT), null);
  f.api.setSource("new", TRAKT, "primary");
  assert.equal(f.api.readProfileSecret(TRAKT), "main");
  f.state.active = "kid";
  f.api.setSource("kid", TRAKT, "own");
  assert.equal(f.api.readProfileSecret(TRAKT), null);
  // The primary always uses its own.
  f.state.active = "me";
  assert.equal(f.api.sourceOf("me", TRAKT), "own");
});

test("an older profile that already held its own connection keeps it", () => {
  const f = fixture("kid");
  f.secrets.set(ME, "main");
  f.secrets.set(KID, "kid's");
  assert.equal(f.api.readProfileSecret(TRAKT), "kid's");
});

test("a profile using the primary's connection refreshes the primary's", () => {
  const f = fixture("kid");
  f.secrets.set(ME, "main");
  f.api.writeProfileSecret(TRAKT, "refreshed");
  assert.equal(f.secrets.get(ME), "refreshed");
  assert.equal(f.secrets.has(KID), false);
});

test("a device-wide copy from an older build becomes the primary's", () => {
  const f = fixture("kid");
  f.secrets.set(TRAKT, "device-wide");
  assert.equal(f.api.readProfileSecret(TRAKT), "device-wide");
  assert.equal(f.secrets.get(ME), "device-wide");
  assert.equal(f.secrets.has(TRAKT), false);
});

test("choices travel newest-first; the first answer worked out is the oldest", () => {
  const f = fixture();
  // Worked out, not chosen: oldest possible, so any choice from elsewhere wins.
  assert.equal(f.api.sourceOf("kid", TRAKT), "primary");
  assert.deepEqual(f.api.sourcesFor("kid")[TRAKT], { t: 1, v: "primary" });
  assert.equal(f.api.applySources("kid", { [TRAKT]: { t: 500, v: "own" } }), true);
  assert.equal(f.api.sourceOf("kid", TRAKT), "own");
  assert.equal(f.api.applySources("kid", { [TRAKT]: { t: 400, v: "primary" } }), false);
  assert.equal(f.api.sourceOf("kid", TRAKT), "own");
  // The primary has no choices to send.
  assert.equal(f.api.sourcesFor("me"), undefined);
});

test("nothing is written down before the store has loaded", () => {
  const f = fixture();
  f.unload();
  assert.equal(f.api.sourceOf("kid", TRAKT), "primary");
  assert.equal(f.api.sourcesFor("kid"), undefined);
});

test("Last.fm stays one connection for the account, in the primary's vault", () => {
  const f = fixture("kid");
  f.secrets.set("harbor.lastfm.v1.sessionKey", "sk");
  assert.equal(f.api.readProfileSecret("harbor.lastfm.v1.sessionKey"), "sk");
  assert.deepEqual(f.api.buildSignins("me", 1000), {
    "harbor.lastfm.v1.sessionKey": { t: 1000, v: "sk" },
  });
  assert.equal(f.api.buildSignins("kid", 1000), undefined);
  assert.equal(f.api.credentialItems().includes("harbor.lastfm.v1.sessionKey"), false);
});
