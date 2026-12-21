// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";
import * as deviceOwner from "../src/lib/account/device-owner.ts";
import { passwordErrorMessage } from "../src/lib/account/error-messages.ts";
import * as passwordKeys from "../src/lib/account/password-keys.ts";

function load(file: string, dependencies: Record<string, unknown>) {
  const output = ts.transpileModule(
    readFileSync(new URL(`../src/${file}`, import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const exports: Record<string, any> = {};
  new Function("require", "exports", output)((name: string) => {
    assert.ok(name in dependencies, `Unexpected dependency: ${name}`);
    return dependencies[name];
  }, exports);
  return exports;
}

type Sent = { url: string; body: Record<string, unknown>; bearer: string | null };

/** The account code as shipped, over a service that answers with `answers` in turn. */
function harness(answers: [number, unknown][]) {
  const values = new Map<string, string>();
  const view = new EventTarget();
  Object.assign(globalThis, {
    window: view,
    localStorage: {
      getItem: (key: string) => values.get(key) ?? null,
      setItem: (key: string, value: string) => values.set(key, value),
      removeItem: (key: string) => values.delete(key),
      key: (index: number) => [...values.keys()][index] ?? null,
      get length() {
        return values.size;
      },
    },
  });
  values.set(
    "harbor.profiles.v1",
    JSON.stringify({ activeId: "a", profiles: [{ id: "a", isPrimary: true }] }),
  );
  const sent: Sent[] = [];
  const endpoints = { HARBOR_API_BASE: "https://fixture.invalid" };
  const safe = {
    safeFetch: async (url: string, init: RequestInit) => {
      sent.push({
        url,
        body: JSON.parse(String(init.body)),
        bearer: new Headers(init.headers).get("Authorization"),
      });
      const [status, body] = answers[sent.length - 1];
      return Response.json(body, { status });
    },
  };
  const auth = load("lib/theme-auth.ts", {
    "@/lib/account/device-owner": deviceOwner,
    "@/lib/config/endpoints": endpoints,
    "@/lib/safe-fetch": safe,
  });
  const fetching = load("lib/account/authenticated-fetch.ts", {
    "@/lib/theme-auth": auth,
    "@/lib/safe-fetch": safe,
  });
  const client = load("lib/account/client.ts", {
    "./authenticated-fetch": fetching,
    "@/lib/theme-auth": auth,
    "@/lib/config/endpoints": endpoints,
    "@/lib/safe-fetch": safe,
  });
  const identity = load("lib/account/identity.ts", {
    "@/lib/theme-auth": auth,
    "@/lib/profile-sync/vault-keys": {},
    "@/lib/profile-sync/scheduler": {},
    "./client": client,
    "./password-keys": passwordKeys,
  });
  const ended: unknown[] = [];
  view.addEventListener("harbor:harbor-signed-out", (e) => ended.push((e as CustomEvent).detail));
  auth.applyAuthResult({ token: "access", refresh: "renew", user: { id: "u1", username: "mira" } });
  return { auth, identity, sent, ended };
}

test("deleting the account proves the password without sending it, then signs out here", async () => {
  const h = harness([[200, { ok: true }]]);
  await h.identity.deleteIdentity("a long password");
  const { authKey } = await passwordKeys.derivePasswordKeys("mira", "a long password");
  assert.deepEqual(h.sent, [
    {
      url: "https://fixture.invalid/themes/api/auth/delete-account",
      body: { username: "mira", authKey },
      bearer: "Bearer access",
    },
  ]);
  assert.equal(h.auth.currentAuthor(), null);
  assert.equal(
    h.auth.sessionEnded(),
    false,
    "nothing asks for a sign-in to an account that is gone",
  );
  assert.deepEqual(
    deviceOwner.ownerChange(),
    { from: "u1", to: null, stage: "parked" },
    "the next launch clears its profiles without putting them away",
  );
  assert.deepEqual(h.ended, [{ accountId: "u1", deleted: true }]);
});

test("a wrong password leaves the account and the sign-in alone", async () => {
  const h = harness([[403, { error: "bad_credentials" }]]);
  await assert.rejects(h.identity.deleteIdentity("not my password"), (e) => {
    assert.deepEqual(passwordErrorMessage(e), {
      kind: "built-in",
      key: "That password isn't right. Try again.",
    });
    return true;
  });
  assert.equal(h.sent.length, 1, "not mistaken for an ended session, which would renew and retry");
  assert.equal(h.auth.currentAuthor()?.id, "u1");
  assert.deepEqual(h.ended, []);
});

test("an ordinary sign-out is not taken for a deletion", async () => {
  const h = harness([[200, { ok: true }]]);
  await h.auth.logoutAuthor();
  assert.deepEqual(h.ended, [{ accountId: "u1", deleted: false }]);
  assert.equal(deviceOwner.ownerChange(), null, "everything stays for the next sign-in");
  assert.equal(deviceOwner.deviceOwner(), "u1");
});
