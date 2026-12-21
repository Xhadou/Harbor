import assert from "node:assert/strict";
import test from "node:test";
import { readFileSync } from "node:fs";
import ts from "typescript";
import * as deviceOwner from "../src/lib/account/device-owner.ts";

function harness() {
  const values = new Map<string, string>();
  const view = new EventTarget();
  Object.assign(globalThis, {
    window: view,
    localStorage: {
      getItem: (key) => values.get(key) ?? null,
      setItem: (key, value) => values.set(key, value),
      removeItem: (key) => values.delete(key),
      get length() {
        return values.size;
      },
      key: (index) => [...values.keys()][index] ?? null,
    },
  });
  const select = (id) => {
    values.set(
      "harbor.profiles.v1",
      JSON.stringify({ activeId: id, profiles: [{ id: "a", isPrimary: true }, { id: "b" }] }),
    );
    view.dispatchEvent(new Event("harbor:profiles-updated"));
  };
  select("a");
  const pending: Array<(response: Response) => void> = [];
  const dependencies = {
    "@/lib/account/device-owner": deviceOwner,
    "@/lib/config/endpoints": { HARBOR_API_BASE: "https://fixture.invalid" },
    "@/lib/safe-fetch": {
      safeFetch: async () => new Promise<Response>((resolve) => pending.push(resolve)),
    },
  };
  const output = ts.transpileModule(
    readFileSync(new URL("../src/lib/theme-auth.ts", import.meta.url), "utf8"),
    {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
    },
  );
  const exports = {};
  new Function("require", "exports", output.outputText)((name) => {
    assert.ok(name in dependencies, `Unexpected dependency: ${name}`);
    return dependencies[name];
  }, exports);
  const auth = exports as typeof import("../src/lib/theme-auth.ts");
  const login = (id: string) =>
    auth.applyAuthResult({
      token: `fixture-access-${id}`,
      refresh: `fixture-refresh-${id}`,
      user: { id, username: id, handle: id },
    });
  const resolve = (index, name) =>
    pending[index](
      Response.json({ token: `fixture-renewed-${name}`, refresh: `fixture-rotated-${name}` }),
    );
  return { auth, select, login, resolve, pending, values };
}

test("an account that is not this device's waits, and the one signed in goes on", async () => {
  const h = harness();
  h.login("author-a");
  const refresh = h.auth.refreshToken();
  h.select("b");
  assert.equal(h.auth.currentAuthor()?.id, "author-a", "every profile shares the sign-in");
  h.login("author-b");
  assert.equal(h.auth.currentAuthor()?.id, "author-a");
  assert.deepEqual(deviceOwner.ownerChange(), { from: "author-a", to: "author-b" });
  assert.equal(JSON.parse(deviceOwner.takeArrival()!).token, "fixture-access-author-b");
  h.resolve(0, "a");
  await refresh;
  assert.equal(h.auth.authToken(), "fixture-renewed-a");
});

test("a renewal from before a sign-out does not touch the next sign-in's", async () => {
  const h = harness();
  h.login("author-a");
  const before = h.auth.refreshToken();
  const same = h.auth.refreshToken();
  assert.equal(h.pending.length, 1, "concurrent callers share the transport request");
  void h.auth.logoutAuthor();
  assert.equal(h.pending.length, 2, "the sign-out tells the service");
  assert.equal(h.auth.currentAuthor(), null);
  h.login("author-a");
  const after = h.auth.refreshToken();
  assert.equal(h.pending.length, 3);
  h.resolve(0, "old");
  await new Promise((resolve) => setTimeout(resolve, 0));
  assert.equal(h.pending.length, 4, "the late token is handed straight back");
  h.pending[3](Response.json({}));
  assert.equal(await before, false);
  assert.equal(await same, false);
  const sameAfter = h.auth.refreshToken();
  h.resolve(2, "new");
  assert.equal(await after, true);
  assert.equal(await sameAfter, true);
  assert.equal(h.auth.authToken(), "fixture-renewed-new");
});

test("a sign-in Nuvio mode kept for itself becomes the device's one", () => {
  const h = harness();
  h.values.set(
    "harbor.theme-session.nuvio",
    JSON.stringify({ token: "fixture-nuvio", user: { id: "n", username: "n" } }),
  );
  h.auth.reloadSession(true);
  assert.equal(h.auth.authToken(), "fixture-nuvio");
  assert.equal(h.values.has("harbor.theme-session.nuvio"), false);
  assert.equal(deviceOwner.deviceOwner(), "n");
});

test("only the primary profile's activity may be written to the account", () => {
  const h = harness();
  assert.equal(h.auth.isAccountOwnerProfile(), true);
  h.select("b");
  assert.equal(h.auth.isAccountOwnerProfile(), false);
});

test("a harmless author metadata update preserves a valid refresh", async () => {
  const h = harness();
  h.login("author-a");
  const pending = h.auth.refreshToken();
  h.auth.applyAvatarUrl("https://fixture.invalid/avatar.png");
  h.resolve(0, "a");
  assert.equal(await pending, true);
  assert.equal(h.auth.authToken(), "fixture-renewed-a");
  assert.equal(h.auth.currentAuthor()?.avatar, "https://fixture.invalid/avatar.png");
});

test("a new login for the same author invalidates the earlier refresh", async () => {
  const h = harness();
  h.login("author-a");
  const pending = h.auth.refreshToken();
  h.auth.applyAuthResult({
    token: "fixture-new-login",
    refresh: "fixture-new-refresh",
    user: { id: "author-a", username: "author-a", handle: "author-a" },
  });
  h.resolve(0, "old");
  assert.equal(await pending, false);
  assert.equal(h.auth.authToken(), "fixture-new-login");
});

test("a refused renewal is remembered until someone signs in or out here", async () => {
  const h = harness();
  h.login("author-a");
  const refused = h.auth.refreshToken();
  h.pending[0](Response.json({ error: "refresh_invalid" }, { status: 401 }));
  assert.equal(await refused, false);
  assert.equal(h.auth.currentAuthor(), null);
  assert.equal(h.auth.sessionEnded(), true);
  assert.equal(h.auth.endedUsername(), "author-a", "its password can still vouch for a PIN");
  h.login("author-a");
  assert.equal(h.auth.sessionEnded(), false);
});

test("signing out on purpose is not reported as being signed out", async () => {
  const h = harness();
  h.values.set("harbor.account.ended", "1");
  await h.auth.logoutAuthor();
  assert.equal(h.auth.sessionEnded(), false);
});
