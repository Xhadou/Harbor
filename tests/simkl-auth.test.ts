// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import ts from "typescript";

type Session = typeof import("../src/lib/simkl/session.ts");
type Client = typeof import("../src/lib/simkl/client.ts");
type DeviceAuth = typeof import("../src/lib/simkl/device-auth.ts");

const KEY = "harbor.simkl.session.v1";
const DAY = 24 * 3600 * 1000;
const WEEK = 7 * DAY;

function loadModule<T>(path: string, mocks: Record<string, unknown>): T {
  const output = ts.transpileModule(readFileSync(new URL(path, import.meta.url), "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const module = { exports: {} };
  new Function("require", "module", "exports", output)(
    (name: string) => {
      assert.ok(name in mocks, `Unexpected module boundary: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
  );
  return module.exports as T;
}

type Call = { path: string; method: string; token: string | null; form: URLSearchParams };
type Reply = { status: number; body?: unknown };

const stored = (over: Record<string, unknown> = {}) => ({
  app: "our-app",
  accessToken: "access-1",
  refreshToken: "refresh-1",
  expiresAt: Date.now() + WEEK,
  username: "me",
  ...over,
});

function harness(saved: unknown, answer: (call: Call) => Reply) {
  const secrets = new Map<string, string>();
  if (saved) secrets.set(KEY, JSON.stringify(saved));
  const calls: Call[] = [];
  let quietlyExpired = 0;
  const config = { SIMKL_CLIENT_ID: "our-app", SIMKL_API_BASE: "https://api.example" };
  const safeFetch = {
    safeFetch: async (url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const call: Call = {
        path: new URL(url).pathname,
        method: init.method ?? "GET",
        token: headers.Authorization?.replace("Bearer ", "") ?? null,
        form: new URLSearchParams(typeof init.body === "string" ? init.body : ""),
      };
      calls.push(call);
      const reply = answer(call);
      return new Response(JSON.stringify(reply.body ?? {}), { status: reply.status });
    },
  };
  const signins = {
    readProfileSecret: (k: string) => secrets.get(k) ?? null,
    writeProfileSecret: (k: string, v: string | null) =>
      v === null ? secrets.delete(k) : secrets.set(k, v),
    expireQuietly: (clear: () => void) => {
      quietlyExpired += 1;
      clear();
    },
  };
  const session = loadModule<Session>("../src/lib/simkl/session.ts", {
    "@/lib/profile-sync/account-signins": signins,
    "@/lib/secret-store": { subscribeSecretsReady: () => () => {} },
    "./pending-sync": { clearPendingWatches: () => {} },
    "./config": config,
  });
  const oauth = loadModule<unknown>("../src/lib/simkl/oauth.ts", {
    "@/lib/safe-fetch": safeFetch,
    "./config": config,
  });
  const client = loadModule<Client>("../src/lib/simkl/client.ts", {
    "@/lib/safe-fetch": safeFetch,
    "@/lib/active-profile-id": { activeProfileId: () => "p1" },
    "./config": config,
    "./session": session,
    "./oauth": oauth,
    "./retry-policy": { simklRetryPolicy: () => ({ delayMs: 0 }) },
    "@/lib/profile-sync/account-signins": signins,
  });
  const auth = loadModule<DeviceAuth>("../src/lib/simkl/device-auth.ts", {
    "./client": client,
    "./session": session,
    "./oauth": oauth,
    "./config": config,
  });
  return {
    session,
    client,
    auth,
    calls,
    saved: () => JSON.parse(secrets.get(KEY) ?? "null"),
    quietlyExpired: () => quietlyExpired,
    refreshes: () => calls.filter((c) => c.form.get("grant_type") === "refresh_token").length,
  };
}

const tokens = (access: string) => ({
  status: 200,
  body: {
    access_token: access,
    refresh_token: "refresh-1",
    expires_in: WEEK / 1000,
    token_type: "Bearer",
    scope: "media:read media:write",
  },
});

test("a sign-in made with the old app reads as not connected", () => {
  const h = harness({ accessToken: "old", username: "me" }, () => ({ status: 200 }));
  assert.equal(h.session.getSession(), null);
});

test("connecting asks for a code with permission to read and write", async () => {
  const h = harness(null, () => ({
    status: 200,
    body: {
      device_code: "device",
      user_code: "ABCD-EFGH",
      verification_uri: "https://simkl.com/pin",
      verification_uri_complete: "https://simkl.com/pin?user_code=ABCD-EFGH",
      expires_in: 900,
      interval: 5,
    },
  }));
  const pin = await h.auth.requestPin();
  assert.equal(h.calls[0].path, "/oauth2/device");
  assert.equal(h.calls[0].method, "POST");
  assert.equal(h.calls[0].form.get("client_id"), "our-app");
  assert.equal(h.calls[0].form.get("scope"), "media:read media:write");
  assert.equal(pin.userCode, "ABCD-EFGH");
  assert.equal(pin.deviceCode, "device");
  assert.equal(pin.deepLinkUrl, "https://simkl.com/pin?user_code=ABCD-EFGH");
});

const pin = {
  userCode: "ABCD-EFGH",
  deviceCode: "device",
  verificationUrl: "https://simkl.com/pin",
  deepLinkUrl: "https://simkl.com/pin?user_code=ABCD-EFGH",
  expiresIn: 900,
  pollIntervalSec: 0,
};

test("polling waits for approval, then keeps everything needed to renew", async () => {
  let asked = 0;
  const h = harness(null, () =>
    ++asked < 3 ? { status: 400, body: { error: "authorization_pending" } } : tokens("access-1"),
  );
  const result: any = await new Promise((done) => h.auth.pollForToken(pin, done));
  assert.equal(result.kind, "authorized");
  assert.equal(h.calls[0].form.get("grant_type"), "urn:ietf:params:oauth:grant-type:device_code");
  assert.equal(h.calls[0].form.get("device_code"), "device");
  assert.equal(result.session.app, "our-app");
  assert.equal(result.session.refreshToken, "refresh-1");
  assert.ok(result.session.expiresAt > Date.now() + 6 * DAY);
});

test("an expired code ends polling", async () => {
  const h = harness(null, () => ({ status: 400, body: { error: "expired_token" } }));
  const result: any = await new Promise((done) => h.auth.pollForToken(pin, done));
  assert.equal(result.kind, "expired");
  assert.equal(h.calls.length, 1);
});

test("a read-only grant is not accepted, since watching could not be recorded", async () => {
  const h = harness(null, () => {
    const reply = tokens("access-1");
    return { ...reply, body: { ...reply.body, scope: "media:read" } };
  });
  const result: any = await new Promise((done) => h.auth.pollForToken(pin, done));
  assert.equal(result.kind, "error");
});

test("a token in its last day is renewed before it is used", async () => {
  const h = harness(stored({ expiresAt: Date.now() + DAY / 2 }), (c) =>
    c.path === "/oauth2/token" ? tokens("access-2") : { status: 200 },
  );
  await h.client.simklRequest("/sync/activities");
  assert.deepEqual(
    h.calls.map((c) => [c.path, c.token]),
    [
      ["/oauth2/token", null],
      ["/sync/activities", "access-2"],
    ],
  );
  assert.equal(h.calls[0].form.get("refresh_token"), "refresh-1");
  assert.equal(h.saved().accessToken, "access-2");
  assert.equal(h.saved().username, "me");
});

test("a refused token is renewed once and the call tried again", async () => {
  const h = harness(stored(), (c) => {
    if (c.path === "/oauth2/token") return tokens("access-2");
    return { status: c.token === "access-2" ? 200 : 401, body: { ok: true } };
  });
  assert.deepEqual(await h.client.simklRequest("/sync/activities"), { ok: true });
  assert.equal(h.refreshes(), 1);
});

test("calls refused together share one renewal", async () => {
  const h = harness(stored(), (c) => {
    if (c.path === "/oauth2/token") return tokens("access-2");
    return { status: c.token === "access-2" ? 200 : 401 };
  });
  await Promise.all([h.client.simklRequest("/a"), h.client.simklRequest("/b")]);
  assert.equal(h.refreshes(), 1);
});

test("a token another device already renewed is used without renewing again", async () => {
  const h = harness(stored(), (c) => {
    if (c.token === "access-1") {
      h.session.setSession(stored({ accessToken: "from-the-tv" }) as never);
      return { status: 401 };
    }
    return { status: 200 };
  });
  await h.client.simklRequest("/a");
  assert.equal(h.refreshes(), 0);
  assert.equal(h.calls.at(-1)?.token, "from-the-tv");
});

test("a spent grant disconnects only this device", async () => {
  const h = harness(stored(), (c) =>
    c.path === "/oauth2/token"
      ? { status: 400, body: { error: "invalid_grant" } }
      : { status: 401 },
  );
  await assert.rejects(h.client.simklRequest("/a"));
  assert.equal(h.saved(), null);
  assert.equal(h.quietlyExpired(), 1);
});

test("a renewal that could not be made keeps the connection", async () => {
  const h = harness(stored(), (c) => ({ status: c.path === "/oauth2/token" ? 502 : 401 }));
  await assert.rejects(h.client.simklRequest("/a"));
  assert.equal(h.saved().accessToken, "access-1");
  assert.equal(h.quietlyExpired(), 0);
});
