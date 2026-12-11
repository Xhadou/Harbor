// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import ts from "typescript";

type Session = typeof import("../src/lib/mal/session.ts");

function load(stored: unknown, clientId: string): Session {
  const output = ts.transpileModule(
    readFileSync(new URL("../src/lib/mal/session.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const mocks: Record<string, unknown> = {
    "@/lib/profile-sync/account-signins": {
      readProfileSecret: () => (stored ? JSON.stringify(stored) : null),
      writeProfileSecret: () => {},
    },
    "@/lib/secret-store": { subscribeSecretsReady: () => () => {} },
    "./config": { MAL_CLIENT_ID: clientId },
  };
  const module = { exports: {} };
  new Function("require", "module", "exports", output)(
    (n: string) => mocks[n],
    module,
    module.exports,
  );
  return module.exports as Session;
}

const connection = (over: Record<string, unknown> = {}) => ({
  app: "ours",
  accessToken: "a",
  refreshToken: "r",
  createdAt: 1,
  expiresAt: Date.now() + 3600_000,
  userName: "me",
  ...over,
});

test("a connection made with this app is read", () => {
  assert.equal(load(connection(), "ours").getSession()?.userName, "me");
});

test("a connection made with another MAL app cannot be renewed here, so it reads as disconnected", () => {
  const { app: _ignored, ...earlier } = connection();
  assert.equal(load(earlier, "ours").getSession(), null);
  assert.equal(load(connection({ app: "theirs" }), "ours").getSession(), null);
});

test("a build without a client id reads no connection at all", () => {
  assert.equal(load(connection({ app: "" }), "").getSession(), null);
});
