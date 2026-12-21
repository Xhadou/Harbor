import "./_localstorage-stub.ts";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import ts from "typescript";

type Lock = `own:${string}` | `parent:${string}`;
type P = {
  id: string;
  passwordHash: string | null;
  kid?: object | null;
  shareStremioWith?: string | null;
};

const source = readFileSync(new URL("../src/lib/pin-reset.ts", import.meta.url), "utf8");
const state = { harbor: null as string | null, harborPassword: "right", loggedOut: [] as string[] };

function load() {
  const modules: Record<string, unknown> = {
    "./account/identity": {
      accountUsername: () => state.harbor,
      confirmPassword: async (p: string) => {
        if (p !== state.harborPassword) throw new Error("bad_credentials");
      },
    },
    "./stremio": {
      login: async (email: string, password: string) => {
        if (password === "wrong") throw new Error("Wrong passphrase");
        return { authKey: `key-${password}`, user: { _id: password, email } };
      },
      logout: async (key: string) => void state.loggedOut.push(key),
    },
  };
  const js = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const module = { exports: {} as Record<string, unknown> };
  new Function("require", "module", "exports", js)(
    (id: string) => {
      if (!(id in modules)) throw new Error(`Unexpected dependency: ${id}`);
      return modules[id];
    },
    module,
    module.exports,
  );
  return module.exports as {
    canResetPin: (l?: string | null) => boolean;
    pinProof: (l: Lock, p: P[]) => { by: string; name: string } | null;
    proveOwner: (proof: object, password: string, l: Lock, p: P[]) => Promise<void>;
    withoutPin: (l: Lock, p: P[]) => Record<string, unknown> | null;
  };
}

const pin = load();
const dad: P = { id: "dad", passwordHash: "h1" };
const kid: P = {
  id: "kid",
  passwordHash: "h2",
  kid: { age: 7, curfewMinutes: 60, parentPinHash: "h3" },
  shareStremioWith: "dad",
};
const all = [dad, kid];

test("the Harbor password is asked for while the device is on a Harbor account", async () => {
  state.harbor = "family";
  const proof = pin.pinProof("own:dad", all);
  assert.deepEqual(proof, { by: "harbor", name: "family" });
  await pin.proveOwner(proof!, "right", "own:dad", all);
  await assert.rejects(pin.proveOwner(proof!, "nope", "own:dad", all), /bad_credentials/);
});

test("without Harbor it is the profile's own Stremio account, or the one it shares", async () => {
  state.harbor = null;
  assert.equal(pin.pinProof("own:dad", all), null, "nobody can vouch for it");
  const session = { authKey: "k", user: { _id: "dad-id", email: "dad@fixture.invalid" } };
  localStorage.setItem("harbor.auth.dad", JSON.stringify(session));
  const proof = pin.pinProof("parent:kid", all);
  assert.deepEqual(proof, { by: "stremio", name: "dad@fixture.invalid" });
  await pin.proveOwner(proof!, "dad-id", "parent:kid", all);
  assert.deepEqual(state.loggedOut, ["key-dad-id"], "no second session is left behind");
  await assert.rejects(pin.proveOwner(proof!, "wrong", "parent:kid", all));
  await assert.rejects(
    pin.proveOwner(proof!, "someone-else", "parent:kid", all),
    /bad_credentials/,
    "another account's password proves nothing",
  );
});

test("only the PIN that was asked for comes off", () => {
  assert.deepEqual(pin.withoutPin("own:kid", all), { passwordHash: null });
  assert.deepEqual(pin.withoutPin("parent:kid", all), {
    kid: { age: 7, curfewMinutes: 60, parentPinHash: null },
  });
  assert.equal(pin.withoutPin("parent:dad", all), null);
  assert.equal(pin.withoutPin("own:gone", all), null);
});

test("a child's one PIN comes off the way in and the way out together", () => {
  const one = [dad, { ...kid, passwordHash: "h3" }];
  const off = { passwordHash: null, kid: { age: 7, curfewMinutes: 60, parentPinHash: null } };
  assert.deepEqual(pin.withoutPin("own:kid", one), off);
  assert.deepEqual(pin.withoutPin("parent:kid", one), off);
});

test("a PIN Nuvio's server keeps is not Harbor's to reset", () => {
  assert.equal(pin.canResetPin("own:nuvio-2"), false);
  assert.equal(pin.canResetPin("parent:nuvio-2"), false);
  assert.equal(pin.canResetPin(undefined), false);
  assert.equal(pin.canResetPin("own:dad"), true);
});
