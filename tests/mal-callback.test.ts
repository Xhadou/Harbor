import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import { isMalCallback, onMalCallback, receiveMalCallback } from "../src/lib/mal/callback";

test("MAL callbacks queue before subscription and reject malformed targets", () => {
  const url = "harbor-mac://mal?code=fixture&state=nonce";
  assert.equal(receiveMalCallback(url), true);
  const received: string[] = [];
  const stop = onMalCallback((value) => received.push(value));
  assert.deepEqual(received, [url]);
  stop();
  for (const invalid of [
    "https://mal?code=x&state=y",
    "harbor://mal?code=x&state=y",
    "harbor-mac://mal/other?code=x&state=y",
    "harbor-mac://mal?code=x",
    "harbor-mac://mal?code=x&code=y&state=z",
  ]) {
    assert.equal(isMalCallback(invalid), false);
  }
});

function authFixture(clientId = "fixture", held: unknown = null) {
  const compiled = ts.transpileModule(
    readFileSync(new URL("../src/lib/mal/auth.ts", import.meta.url), "utf8"),
    {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
    },
  ).outputText;
  const values = new Map<string, string>();
  let profile = "default";
  let calls = 0;
  let saved: unknown;
  const requests: { url: string; init: any }[] = [];
  const api: Record<string, any> = {};
  const deps: Record<string, unknown> = {
    "./config": {
      MAL_CLIENT_ID: clientId,
      MAL_AUTHORIZE_URL: "https://mal.example/authorize",
      MAL_TOKEN_URL: "https://mal.example/token",
      MAL_REDIRECT_URI: "harbor-mac://mal",
    },
    "./session": {
      getSession: () => held,
      setSession: (value: unknown) => {
        saved = value;
      },
    },
    "@/lib/profile-sync/account-signins": { expireQuietly: (clear: () => void) => clear() },
    "@/lib/active-profile-id": { activeProfileId: () => profile },
  };
  new Function("require", "exports", "sessionStorage", "window", "fetch", compiled)(
    (name: string) => deps[name],
    api,
    {
      getItem: (key: string) => values.get(key) ?? null,
      setItem: (key: string, value: string) => values.set(key, value),
      removeItem: (key: string) => values.delete(key),
    },
    {},
    async (url: string, init: unknown) => {
      calls++;
      requests.push({ url, init });
      return {
        ok: true,
        json: async () =>
          url.includes("token")
            ? { access_token: "fixture-access", refresh_token: "fixture-refresh", expires_in: 3600 }
            : { name: "Fixture" },
      };
    },
  );
  return {
    api,
    requests,
    calls: () => calls,
    saved: () => saved,
    switchProfile: () => {
      profile = "other";
    },
  };
}

test("MAL automatic completion validates state and exchanges the matching verifier", async () => {
  const f = authFixture();
  const request = new URL(f.api.buildAuthorizeUrl());
  const state = request.searchParams.get("state");
  assert.match(state!, /^[A-Za-z0-9._~-]{64}$/);
  await assert.rejects(
    f.api.completeAuthorization("harbor-mac://mal?code=fixture&state=wrong", true),
    /another attempt/,
  );
  assert.equal(f.calls(), 0);
  await f.api.completeAuthorization(`harbor-mac://mal?code=fixture&state=${state}`, true);
  assert.equal(f.calls(), 2);
  assert.ok(f.saved());
  await assert.rejects(
    f.api.completeAuthorization(`harbor-mac://mal?code=fixture&state=${state}`, true),
    /expired/,
  );
});

test("cancelled attempts and changed profiles cannot complete a MAL login", async () => {
  const f = authFixture();
  f.api.buildAuthorizeUrl();
  f.api.cancelAuthorization();
  await assert.rejects(f.api.completeAuthorization("fixture"), /expired/);
  f.api.buildAuthorizeUrl();
  f.switchProfile();
  await assert.rejects(f.api.completeAuthorization("fixture"), /expired/);
  assert.equal(f.calls(), 0);
});

test("MAL is asked directly with the app's public id and no secret", async () => {
  const f = authFixture();
  const request = new URL(f.api.buildAuthorizeUrl());
  assert.equal(request.searchParams.get("client_id"), "fixture");
  assert.equal(request.searchParams.get("redirect_uri"), "harbor-mac://mal");
  const state = request.searchParams.get("state");
  const session = await f.api.completeAuthorization(
    `harbor-mac://mal?code=fixture-code&state=${state}`,
    true,
  );
  const exchange = f.requests[0];
  assert.equal(exchange.url, "https://mal.example/token");
  assert.equal(exchange.init.method, "POST");
  assert.equal(exchange.init.headers["Content-Type"], "application/x-www-form-urlencoded");
  assert.equal(exchange.init.headers.Authorization, undefined);
  const form = new URLSearchParams(exchange.init.body);
  assert.equal(form.get("client_id"), "fixture");
  assert.equal(form.get("grant_type"), "authorization_code");
  assert.equal(form.get("code"), "fixture-code");
  assert.equal(form.get("redirect_uri"), "harbor-mac://mal");
  assert.equal(form.get("code_verifier"), request.searchParams.get("code_challenge"));
  assert.equal(form.has("client_secret"), false);
  assert.equal(session.app, "fixture");
});

test("a build without a MAL client id refuses to start a connection", () => {
  assert.throws(() => authFixture("").api.buildAuthorizeUrl(), /not set up/);
});

test("renewing sends the refresh token and keeps the app it belongs to", async () => {
  const held = {
    app: "fixture",
    accessToken: "old",
    refreshToken: "old-refresh",
    createdAt: 1,
    expiresAt: 2,
    userName: "me",
  };
  const f = authFixture("fixture", held);
  const next = await f.api.refreshAccessToken();
  const form = new URLSearchParams(f.requests[0].init.body);
  assert.equal(f.requests[0].url, "https://mal.example/token");
  assert.equal(form.get("grant_type"), "refresh_token");
  assert.equal(form.get("refresh_token"), "old-refresh");
  assert.equal(form.get("client_id"), "fixture");
  assert.equal(next.app, "fixture");
  assert.equal(next.accessToken, "fixture-access");
  assert.equal(next.userName, "me");
});
