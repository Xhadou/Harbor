// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

type Revs = typeof import("../src/lib/profile-sync/revs.ts");

function load(): Revs {
  const source = readFileSync(new URL("../src/lib/profile-sync/revs.ts", import.meta.url), "utf8");
  const code = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const data = new Map<string, string>();
  const mocks: Record<string, unknown> = {
    "@/lib/storage-recovery": {
      setItemWithRecovery: (k: string, v: string) => void data.set(k, v),
    },
    "./keys": {
      ACCOUNT_KEY: "account",
      LAST_PULL_KEY: "lastPull",
      REVS_KEY: "revs",
      SENT_KEY: "sent",
      readJson: (k: string, fallback: unknown) =>
        data.has(k) ? JSON.parse(data.get(k)!) : fallback,
      removeKey: (k: string) => void data.delete(k),
    },
  };
  const module = { exports: {} };
  new Function("require", "module", "exports", code)(
    (name: string) => {
      assert.ok(name in mocks, `Unexpected dependency: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
  );
  return module.exports as Revs;
}

test("a forgotten sent hash lets the same value be sent again", () => {
  const revs = load();
  revs.markSent("account:vaultkeys", '{"kid":"k"}');
  revs.markSent("account:profiles", "[]");
  assert.equal(revs.matchesSent("account:vaultkeys", '{"kid":"k"}'), true);

  revs.forgetSent("account:vaultkeys");

  assert.equal(revs.matchesSent("account:vaultkeys", '{"kid":"k"}'), false);
  assert.equal(revs.sentHash("account:vaultkeys"), null);
  assert.equal(revs.matchesSent("account:profiles", "[]"), true, "other keys keep their hash");
});

test("forgetting a key that was never sent changes nothing", () => {
  const revs = load();
  revs.forgetSent("account:vaultkeys");
  assert.equal(revs.sentHash("account:vaultkeys"), null);
});
