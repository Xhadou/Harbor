import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

// The account's sign-ins ride in the vault with newest-wins: a token refreshed or a service
// disconnected on one device must reach the others, and an older copy must never come back.

function fixture() {
  const secrets = new Map<string, string>();
  const local = new Map<string, string>();
  const events: string[] = [];
  let listener: ((key: string, value: string | null) => void) | null = null;
  const set = (key: string, value: string | null) => {
    if (value == null) secrets.delete(key);
    else secrets.set(key, value);
    listener?.(key, value);
  };
  const mocks: Record<string, unknown> = {
    "@/lib/secret-store": {
      SECRETS_READY: "harbor:secrets-ready",
      getSecret: (k: string) => secrets.get(k) ?? null,
      setSecret: set,
      readSharedSecret: (k: string) => secrets.get(k) ?? null,
      writeSharedSecret: set,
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
    { dispatchEvent: (e: Event) => events.push(e.type) },
    {
      getItem: (k: string) => local.get(k) ?? null,
      setItem: (k: string, v: string) => local.set(k, v),
    },
  );
  return { api, secrets, events, set };
}

const TRAKT = "harbor.trakt.session.v1";

test("nothing ever held here is left out", () => {
  const f = fixture();
  assert.equal(f.api.buildSignins(1000), undefined);
});

test("a sign-in is sent with when it changed, and keeps that time until it changes again", () => {
  const f = fixture();
  f.secrets.set(TRAKT, "a");
  assert.deepEqual(f.api.buildSignins(1000), { [TRAKT]: { t: 1000, v: "a" } });
  assert.deepEqual(f.api.buildSignins(2000), { [TRAKT]: { t: 1000, v: "a" } });
  f.secrets.set(TRAKT, "b");
  assert.deepEqual(f.api.buildSignins(3000), { [TRAKT]: { t: 3000, v: "b" } });
});

test("a newer one from another device replaces this one; an older one doesn't", () => {
  const f = fixture();
  f.secrets.set(TRAKT, "mine");
  f.api.buildSignins(2000);
  assert.equal(f.api.applySignins({ [TRAKT]: { t: 1000, v: "old" } }), false);
  assert.equal(f.secrets.get(TRAKT), "mine");
  assert.equal(f.api.applySignins({ [TRAKT]: { t: 3000, v: "refreshed" } }), true);
  assert.equal(f.secrets.get(TRAKT), "refreshed");
  assert.deepEqual(f.events, ["harbor:secrets-ready"]);
  // It keeps the other device's time, so it isn't sent back as a newer change.
  assert.deepEqual(f.api.buildSignins(9000), { [TRAKT]: { t: 3000, v: "refreshed" } });
});

test("a disconnect travels and stays: the old connection doesn't come back", () => {
  const f = fixture();
  f.api.applySignins({ [TRAKT]: { t: 1000, v: "a" } });
  assert.equal(f.secrets.get(TRAKT), "a");
  f.api.applySignins({ [TRAKT]: { t: 2000, v: null } });
  assert.equal(f.secrets.has(TRAKT), false);
  assert.equal(f.api.applySignins({ [TRAKT]: { t: 1000, v: "a" } }), false);
  assert.deepEqual(f.api.buildSignins(5000), { [TRAKT]: { t: 2000, v: null } });
});

test("a change made here is stamped at once and asks for a reseal; one taken from elsewhere isn't", () => {
  const f = fixture();
  let reseals = 0;
  f.api.startSigninTriggers(() => reseals++);
  f.set(TRAKT, "connected-here");
  assert.equal(reseals, 1);
  f.api.applySignins({ [TRAKT]: { t: Date.now() + 60_000, v: "from-tv" } });
  assert.equal(reseals, 1);
  f.set("harbor.unrelated", "x");
  assert.equal(reseals, 1);
});

test("keys that aren't the account's sign-ins are ignored", () => {
  const f = fixture();
  assert.equal(
    f.api.applySignins({ "harbor.auth.me": { t: 1, v: "x" }, [TRAKT]: { t: "1", v: "y" } }),
    false,
  );
  assert.equal(f.secrets.size, 0);
});

test("a refused connection is cleared here only: it isn't sent as a disconnect, and a newer one replaces it", () => {
  const f = fixture();
  let reseals = 0;
  f.api.startSigninTriggers(() => reseals++);
  f.api.applySignins({ [TRAKT]: { t: 1000, v: "stale" } });
  f.api.expireQuietly(() => f.set(TRAKT, null));
  assert.equal(reseals, 0);
  // Sent with its old time, so a device holding the live token keeps it...
  assert.deepEqual(f.api.buildSignins(9000), { [TRAKT]: { t: 1000, v: null } });
  // ...and the live token from the device that refreshed is taken here.
  assert.equal(f.api.applySignins({ [TRAKT]: { t: 2000, v: "live" } }), true);
  assert.equal(f.secrets.get(TRAKT), "live");
});
