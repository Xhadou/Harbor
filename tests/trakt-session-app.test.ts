// @ts-expect-error Node types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

function sessionFor(stored: object) {
  const module = { exports: {} };
  const output = ts.transpileModule(
    readFileSync(new URL("../src/lib/trakt/session.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const mocks: Record<string, object> = {
    "@/lib/profile-sync/account-signins": { readProfileSecret: () => JSON.stringify(stored) },
    "@/lib/secret-store": { subscribeSecretsReady: () => {} },
    "./config": { TRAKT_CLIENT_ID: "ours", REFRESH_THRESHOLD_SEC: 0 },
    "./pending-sync": {},
  };
  new Function("require", "module", "exports", output)(
    (name: string) => mocks[name],
    module,
    module.exports,
  );
  return (module.exports as typeof import("../src/lib/trakt/session.ts")).getSession();
}

const tokens = { accessToken: "a", refreshToken: "r", createdAt: 1, expiresIn: 2, username: "me" };

test("a Trakt sign-in is used only by the app it was issued to", () => {
  assert.equal(sessionFor({ ...tokens, app: "ours" })?.accessToken, "a");
  assert.equal(sessionFor({ ...tokens, app: "another" }), null);
  // Saved before the issuing app was recorded.
  assert.equal(sessionFor(tokens), null);
});
