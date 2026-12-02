// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";
import type { LocalProfileLike, WireProfile } from "../src/lib/profile-sync/types.ts";

type Roster = typeof import("../src/lib/profile-sync/roster.ts");

function loadRoster(): Roster {
  const output = ts.transpileModule(
    readFileSync(new URL("../src/lib/profile-sync/roster.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const module = { exports: {} };
  new Function("require", "module", "exports", output)(
    () => ({}),
    module,
    module.exports,
  );
  return module.exports as Roster;
}

const { planRoster } = loadRoster();

function local(id: string, over: Partial<LocalProfileLike> = {}): LocalProfileLike {
  return {
    id,
    name: `Guest ${id}`,
    avatar: null,
    color: "#fff",
    isPrimary: false,
    kid: null,
    hideContent: null,
    lockedTabs: null,
    createdAt: 1,
    ...over,
  };
}

function wire(syncId: string, over: Partial<WireProfile> = {}): WireProfile {
  return {
    syncId,
    name: syncId,
    avatar: null,
    color: "#000",
    isPrimary: false,
    kid: null,
    hideContent: null,
    lockedTabs: null,
    settingsLinked: true,
    createdAt: 1,
    updatedAt: 1,
    deletedAt: null,
    ...over,
  };
}

test("a new device's own primary becomes the account's primary instead of a duplicate", () => {
  const plan = planRoster({
    local: [local("fresh", { isPrimary: true, passwordHash: "pin" })],
    server: [wire("s-me", { name: "Pratyush", isPrimary: true }), wire("s-kid", { name: "Kid" })],
    firstPull: true,
    mapping: {},
  });
  assert.equal(plan.kind, "adopt");
  if (plan.kind !== "adopt") return;
  assert.deepEqual(plan.push, [], "nothing of the fresh primary goes up");
  assert.deepEqual(plan.apply.dropLocalIds, [], "nothing local is deleted");
  const me = plan.apply.replaceWith.find((p) => p.id === "fresh");
  assert.ok(me, "the local id is kept, so its data stays with it");
  assert.equal(me.name, "Pratyush");
  assert.equal(me.isPrimary, true);
  assert.equal(me.passwordHash, "pin", "device-local PIN carries across");
  assert.equal(plan.apply.syncIdByLocalId.fresh, "s-me");
  assert.equal(plan.apply.replaceWith.length, 2);
  assert.equal(plan.apply.replaceWith.filter((p) => p.isPrimary).length, 1);
});

test("a device already mapped keeps its mapping and other local profiles are pushed", () => {
  const plan = planRoster({
    local: [local("a", { isPrimary: true }), local("b")],
    server: [wire("s-a", { isPrimary: true })],
    firstPull: true,
    mapping: { a: "s-a" },
  });
  assert.equal(plan.kind, "adopt");
  if (plan.kind !== "adopt") return;
  assert.equal(plan.apply.syncIdByLocalId.a, "s-a");
  assert.deepEqual(
    plan.push.map((p) => p.id),
    ["b"],
  );
});

test("later pulls never remap a primary", () => {
  const plan = planRoster({
    local: [local("x", { isPrimary: true })],
    server: [wire("s-me", { isPrimary: true })],
    firstPull: false,
    mapping: {},
  });
  assert.equal(plan.kind, "adopt");
  if (plan.kind !== "adopt") return;
  assert.equal(plan.apply.syncIdByLocalId.x, undefined);
  assert.equal(plan.apply.replaceWith.find((p) => p.id === "x")?.isPrimary, false);
});

test("an empty account is seeded from this device", () => {
  const plan = planRoster({
    local: [local("a", { isPrimary: true })],
    server: [],
    firstPull: true,
    mapping: {},
  });
  assert.equal(plan.kind, "seed");
});
