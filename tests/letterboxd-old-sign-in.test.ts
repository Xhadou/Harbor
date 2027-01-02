import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

// The sign-in the app used to make with Stremboxd is removed from the device. Its username is
// kept, and a profile that used the primary's connection leaves the primary's alone.

const KEY = "harbor.letterboxd.session.v1";

function compile(path: string, mocks: Record<string, unknown>): any {
  const output = ts.transpileModule(readFileSync(path, "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const exports = {};
  new Function("require", "exports", output)((name: string) => {
    assert.ok(name in mocks, `unexpected import ${name}`);
    return mocks[name];
  }, exports);
  return exports;
}

function fixture(active: string, stored: Record<string, string>, loaded = true) {
  const secrets = new Map(Object.entries(stored));
  const signins = compile("src/lib/profile-sync/account-signins.ts", {
    "@/lib/active-profile-id": { activeProfileId: () => active },
    "@/lib/profile-sync/roster-store": {
      readLocalRoster: () => [
        { id: "me", isPrimary: true, createdAt: 0 },
        { id: "other", isPrimary: false, createdAt: 0 },
      ],
    },
    "@/lib/secret-store": {
      SECRETS_READY: "harbor:secrets-ready",
      getSecret: (k: string) => secrets.get(k) ?? null,
      setSecret: (k: string, v: string | null) =>
        v == null ? secrets.delete(k) : secrets.set(k, v),
      secretsLoaded: () => loaded,
      subscribeSecretChanges: () => () => {},
    },
  });
  const { retireLetterboxdSignIn } = compile("src/lib/stremboxd/old-sign-in.ts", {
    "@/lib/profile-sync/account-signins": signins,
  });
  const kept: string[] = [];
  retireLetterboxdSignIn((name: string) => kept.push(name));
  return { secrets, kept, signins };
}

const session = (username: string) => JSON.stringify({ username, userToken: "t", userId: "u" });

test("the stored sign-in is deleted and its username handed over first", () => {
  const { secrets, kept } = fixture("me", { [`${KEY}.me`]: session("film-fan") });
  assert.deepEqual(kept, ["film-fan"]);
  assert.equal(secrets.size, 0);
});

test("a copy from before profiles chose is the primary's, and goes too", () => {
  const { secrets, kept } = fixture("me", { [KEY]: session("film-fan") });
  assert.deepEqual(kept, ["film-fan"]);
  assert.equal(secrets.size, 0);
});

test("another profile does not touch the primary's sign-in", () => {
  const { secrets, kept } = fixture("other", { [`${KEY}.me`]: session("film-fan") });
  assert.deepEqual(kept, []);
  assert.equal(secrets.has(`${KEY}.me`), true);
});

test("an unreadable sign-in is deleted without a username", () => {
  const { secrets, kept } = fixture("me", { [`${KEY}.me`]: "{" });
  assert.deepEqual(kept, []);
  assert.equal(secrets.size, 0);
});

test("nothing is decided before the saved sign-ins have been read", () => {
  const { secrets, kept } = fixture("me", { [`${KEY}.me`]: session("film-fan") }, false);
  assert.deepEqual(kept, []);
  assert.equal(secrets.size, 1);
});

test("the sign-in no longer travels between devices", () => {
  const { signins } = fixture("me", {});
  assert.equal(signins.SIGNIN_KEYS.includes(KEY), false);
  assert.equal(signins.applySignins("me", { [KEY]: { t: 5, v: session("back") } }), false);
});
