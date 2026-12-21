import assert from "node:assert/strict";
import test from "node:test";
import { readFileSync } from "node:fs";
import ts from "typescript";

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

test("a token refresh cannot apply an old account's credentials to a newly signed-in one", async () => {
  const h = harness();
  h.login("author-a");
  const refresh = h.auth.refreshToken();
  h.select("b");
  assert.equal(h.auth.currentAuthor()?.id, "author-a", "every profile shares the sign-in");
  h.login("author-b");
  h.resolve(0, "old-a");
  assert.equal(await refresh, false);
  assert.equal(h.auth.authToken(), "fixture-access-author-b");
  h.select("a");
  assert.equal(h.auth.authToken(), "fixture-access-author-b");
});

test("an old account's completion does not clear the new one's pending refresh", async () => {
  const h = harness();
  h.login("author-a");
  const a = h.auth.refreshToken();
  const sameA = h.auth.refreshToken();
  assert.equal(h.pending.length, 1, "concurrent callers share the transport request");
  h.login("author-b");
  const b = h.auth.refreshToken();
  assert.equal(h.pending.length, 2);
  h.resolve(0, "a");
  assert.equal(await a, false);
  assert.equal(await sameA, false);
  const sameB = h.auth.refreshToken();
  assert.equal(h.pending.length, 2);
  h.resolve(1, "b");
  assert.equal(await b, true);
  assert.equal(await sameB, true);
  assert.equal(h.auth.authToken(), "fixture-renewed-b");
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
