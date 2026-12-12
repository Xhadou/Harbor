// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

type Client = typeof import("../src/lib/profile-sync/client.ts");

const OWN = new Set(["vault", "sealed.watching"]);

/** client.ts against two fake servers; `api` and `own` are the configured bases. */
function load(
  api: string,
  own: string,
  answers: { harbor?: () => Promise<unknown>; own?: () => Promise<unknown> } = {},
) {
  const calls: string[] = [];
  const docs = [
    { key: "account:profiles", rev: 3, value: { profiles: [] } },
    { key: "s1:vault", rev: 4, value: { v: 1 } },
    { key: "s1:sealed.watching", rev: 5, value: { v: 2 } },
  ];
  const answer = async () => ({ rev: 9, serverTime: "now", docs });
  const output = ts.transpileModule(
    readFileSync(new URL("../src/lib/profile-sync/client.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const mocks: Record<string, unknown> = {
    "@/lib/config/endpoints": { HARBOR_API_BASE: api, HARBOR_VAULT_SYNC_BASE: own },
    "@/lib/social/client": {
      socialGet: (path: string) => (calls.push(`harbor${path}`), (answers.harbor ?? answer)()),
      socialPost: async () => ({}),
    },
    "@/lib/theme-auth": { authToken: () => "t", refreshTokenValue: () => "r" },
    "./own-backend": {
      isOwnBackendKey: (key: string) => OWN.has(key.slice(key.lastIndexOf(":") + 1)),
      ownGet: (path: string) => (calls.push(`own${path}`), (answers.own ?? answer)()),
      ownPost: async () => ({}),
    },
  };
  const module = { exports: {} };
  new Function("require", "module", "exports", output)(
    (name: string) => {
      assert.ok(name in mocks, `Unexpected dependency: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
  );
  return { client: module.exports as Client, calls };
}

test("one state request when both bases are the same server", async () => {
  for (const [api, own] of [
    ["https://h.example", "https://h.example"],
    ["https://h.example", "https://h.example/"],
    ["https://h.example", "https://h.example/themes/api"],
  ]) {
    const { client, calls } = load(api, own);
    const state = await client.fetchSyncState();
    assert.equal(calls.length, 1, `${api} vs ${own}: ${calls.join(", ")}`);
    assert.deepEqual(
      state.docs.map((d) => d.key),
      ["account:profiles", "s1:vault", "s1:sealed.watching"],
    );
  }
});

test("two state requests when the own service is elsewhere, each keeping its own keys", async () => {
  const { client, calls } = load("https://h.example", "https://vault.example");
  const state = await client.fetchSyncState();
  assert.deepEqual(calls.sort(), ["harbor/sync/v1/state", "own/sync/v1/state"]);
  assert.deepEqual(
    state.docs.map((d) => d.key),
    ["account:profiles", "s1:vault", "s1:sealed.watching"],
  );
});

const SAME = ["https://h.example", "https://h.example"] as const;

test("with one server, a state request that fails is a failed pull, not an empty account", async () => {
  const unreachable = Object.assign(new Error("offline"), { status: 0 });
  const { client, calls } = load(...SAME, {
    harbor: async () => {
      throw unreachable;
    },
  });
  await assert.rejects(() => client.fetchSyncState(), unreachable);
  assert.equal(calls.length, 1, "one request, no fallback to a second");
});

test("with one server, an answer that is not a state document is a failed pull too", async () => {
  for (const body of [{}, null, "<html>captive portal</html>", { docs: "none" }]) {
    const { client } = load(...SAME, { harbor: async () => body });
    await assert.rejects(
      () => client.fetchSyncState(),
      (error: { status?: number }) => error.status === 502,
      JSON.stringify(body),
    );
  }
});

test("with two servers, either one failing fails the whole pull rather than returning half", async () => {
  const down = async () => {
    throw Object.assign(new Error("down"), { status: 503 });
  };
  for (const answers of [{ harbor: down }, { own: down }]) {
    const { client } = load("https://h.example", "https://vault.example", answers);
    await assert.rejects(() => client.fetchSyncState(), { status: 503 });
  }
});
