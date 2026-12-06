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
  new Function("require", "module", "exports", output)(() => ({}), module, module.exports);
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

test("who shares whose Stremio login crosses devices as syncIds and lands as local ids", () => {
  const { buildRosterValue } = loadRoster();
  const sent = buildRosterValue(
    [local("mum", { isPrimary: true }), local("kid", { shareStremioWith: "mum" })],
    { mum: "s-mum", kid: "s-kid" },
    [],
  );
  assert.equal(sent.profiles.find((p) => p.syncId === "s-kid")?.shareStremioWith, "s-mum");

  const plan = planRoster({ local: [], server: sent.profiles, firstPull: true, mapping: {} });
  assert.equal(plan.kind, "adopt");
  if (plan.kind !== "adopt") return;
  const localOf = (sid: string) =>
    Object.entries(plan.apply.syncIdByLocalId).find(([, s]) => s === sid)?.[0];
  const kid = plan.apply.replaceWith.find((p) => p.id === localOf("s-kid"));
  assert.equal(kid?.shareStremioWith, localOf("s-mum"));
});

test("a roster written before sharing travelled leaves the local choice alone", () => {
  const old = wire("s-kid");
  delete (old as Partial<WireProfile>).shareStremioWith;
  const plan = planRoster({
    local: [local("kid", { shareStremioWith: "mum" })],
    server: [old],
    firstPull: false,
    mapping: { kid: "s-kid" },
  });
  if (plan.kind !== "adopt") return assert.fail("expected adopt");
  assert.equal(plan.apply.replaceWith[0].shareStremioWith, undefined);
});

test("a link to a profile with no syncId yet is left out instead of sent as unlinked", () => {
  const { buildRosterValue } = loadRoster();
  const sent = buildRosterValue(
    [local("mum", { isPrimary: true }), local("kid", { shareStremioWith: "mum" })],
    { kid: "s-kid" },
    [],
  );
  const kid = sent.profiles.find((p) => p.syncId === "s-kid");
  assert.ok(kid && !("shareStremioWith" in kid));
});

test("profiles a sign-out removed come back under their old ids, with their device-only locks", () => {
  const plan = planRoster({
    local: [local("stand-in", { isPrimary: true, bootstrap: true })],
    server: [
      wire("s-me", { name: "Pratyush", isPrimary: true }),
      wire("s-kid", { name: "Kid", kid: { age: 7, curfewMinutes: null } }),
    ],
    firstPull: true,
    mapping: { "old-me": "s-me", "old-kid": "s-kid" },
    stashed: [
      local("old-me", { isPrimary: true, passwordHash: "pw" }),
      local("old-kid", { kid: { age: 7, curfewMinutes: null, parentPinHash: "pin" } }),
    ],
  });
  assert.equal(plan.kind, "adopt");
  if (plan.kind !== "adopt") return;
  const ids = plan.apply.replaceWith.map((p) => p.id).sort();
  assert.deepEqual(ids, ["old-kid", "old-me"]);
  assert.equal(plan.apply.replaceWith.find((p) => p.id === "old-me")?.passwordHash, "pw");
  assert.equal(plan.apply.replaceWith.find((p) => p.id === "old-kid")?.kid?.parentPinHash, "pin");
  // The stand-in is dropped, not uploaded as a second primary.
  assert.deepEqual(plan.apply.dropLocalIds, ["stand-in"]);
  assert.deepEqual(plan.push, []);
});

test("a profile made while signed out is kept and uploaded next to the returning ones", () => {
  const plan = planRoster({
    local: [local("made-offline", { isPrimary: true })],
    server: [wire("s-me", { name: "Pratyush", isPrimary: true })],
    firstPull: true,
    mapping: { "old-me": "s-me" },
    stashed: [local("old-me", { isPrimary: true })],
  });
  assert.equal(plan.kind, "adopt");
  if (plan.kind !== "adopt") return;
  assert.ok(plan.apply.replaceWith.some((p) => p.id === "old-me" && p.isPrimary));
  const offline = plan.apply.replaceWith.find((p) => p.id === "made-offline");
  assert.equal(offline?.isPrimary, false);
  assert.deepEqual(
    plan.push.map((p) => p.id),
    ["made-offline"],
  );
});
