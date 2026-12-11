// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import ts from "typescript";

type Auth = typeof import("../src/lib/anilist/auth.ts");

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

const WEEK = 7 * 24 * 3600;

function jwt(payload: Record<string, unknown>): string {
  const part = (o: unknown) => Buffer.from(JSON.stringify(o)).toString("base64url");
  return `${part({ alg: "RS256" })}.${part(payload)}.signature`;
}

function harness(
  viewer: () => Promise<unknown> = async () => ({ id: 7, name: "me", avatar: null }),
) {
  const asked: string[] = [];
  const saved: unknown[] = [];
  const auth = loadModule<Auth>("../src/lib/anilist/auth.ts", {
    "./config": {
      ANILIST_AUTHORIZE_URL: "https://anilist.example/authorize",
      ANILIST_CLIENT_ID: "12345",
    },
    "./queries": {
      fetchViewer: async (token: string) => {
        asked.push(token);
        return viewer();
      },
    },
    "./session": { setSession: (s: unknown) => saved.push(s) },
  });
  return { auth, asked, saved };
}

test("connecting asks AniList for a token directly, with no secret and no exchange", () => {
  const url = new URL(harness().auth.buildAuthorizeUrl());
  assert.equal(url.origin + url.pathname, "https://anilist.example/authorize");
  assert.equal(url.searchParams.get("client_id"), "12345");
  assert.equal(url.searchParams.get("response_type"), "token");
  assert.equal(url.searchParams.has("redirect_uri"), false);
});

test("the token is found in whatever the person pasted", () => {
  const { auth } = harness();
  const token = jwt({ exp: 1 });
  assert.equal(auth.extractAnilistToken(token), token);
  assert.equal(auth.extractAnilistToken(`  "${token}"\n`), token);
  assert.equal(
    auth.extractAnilistToken(
      `https://anilist.co/api/v2/oauth/pin#access_token=${token}&token_type=Bearer&expires_in=31536000`,
    ),
    token,
  );
  assert.equal(auth.extractAnilistToken(`access_token=${token}&token_type=Bearer`), token);
  assert.equal(auth.extractAnilistToken("   "), "");
});

test("the session is saved for the account the token belongs to", async () => {
  const { auth, asked, saved } = harness();
  const token = jwt({ exp: Math.floor(Date.now() / 1000) + WEEK });
  const session = await auth.completeAuthorization(token);
  assert.deepEqual(asked, [token]);
  assert.deepEqual(saved, [session]);
  assert.equal(session.accessToken, token);
  assert.equal(session.userId, 7);
  assert.equal(session.userName, "me");
  // The token says when it ends.
  assert.ok(Math.abs(session.expiresAt - (Date.now() + WEEK * 1000)) < 5000);
});

test("without an end in the token, the address's or a year's is used", async () => {
  const a = await harness().auth.completeAuthorization(
    `https://anilist.co/x#access_token=plain-token&expires_in=${WEEK}`,
  );
  assert.ok(Math.abs(a.expiresAt - (Date.now() + WEEK * 1000)) < 5000);
  const b = await harness().auth.completeAuthorization("plain-token");
  assert.ok(Math.abs(b.expiresAt - (Date.now() + 365 * 24 * 3600 * 1000)) < 5000);
});

test("nothing pasted, or a token AniList does not accept, is not saved", async () => {
  const empty = harness();
  await assert.rejects(empty.auth.completeAuthorization("  "), /Paste/);
  const refused = harness(async () => {
    throw new Error("401");
  });
  await assert.rejects(refused.auth.completeAuthorization("nope"), /did not accept/);
  assert.deepEqual(refused.saved, []);
});
