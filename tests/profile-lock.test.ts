// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { launchProfile, refuseProfileSelect } from "../src/lib/profile-sync/profile-lock.ts";

const parent = { id: "parent", passwordHash: null, kid: null };
const locked = { id: "locked", passwordHash: "own", kid: null };
const held = { id: "held", passwordHash: null, kid: { parentPinHash: "pin" } };
const free = { id: "free", passwordHash: null, kid: { parentPinHash: null } };
const all = [parent, locked, held, free];
const none = new Set<string>();

test("a launch starts on the default profile", () => {
  assert.equal(launchProfile(all, "free", "parent"), parent);
  assert.equal(launchProfile(all, null, "parent"), parent);
  assert.equal(launchProfile(all, "gone", "parent"), parent);
});

test("a relaunch leaves a child's profile on while a parent PIN holds it", () => {
  assert.equal(launchProfile(all, "held", "parent"), null);
});

test("a launch never starts on a locked, missing or unchosen default", () => {
  assert.equal(launchProfile(all, "parent", "locked"), null);
  assert.equal(launchProfile(all, "parent", "gone"), null);
  assert.equal(launchProfile(all, "parent", ""), null);
});

test("leaving a held child's profile takes the parent PIN, whoever asks", () => {
  assert.equal(refuseProfileSelect(parent, none, undefined, held), true);
  assert.equal(refuseProfileSelect(parent, none, { parentAllowed: true }, held), false);
  assert.equal(refuseProfileSelect(held, none, undefined, held), false);
  assert.equal(refuseProfileSelect(parent, none, undefined, free), false);
});

test("the parent PIN does not open a profile with a PIN of its own", () => {
  assert.equal(refuseProfileSelect(locked, none, { parentAllowed: true }, held), true);
  assert.equal(refuseProfileSelect(locked, none, { unlocked: true }, held), false);
  assert.equal(refuseProfileSelect(locked, new Set(["locked"]), undefined, parent), false);
  assert.equal(refuseProfileSelect(locked, new Set(["locked"]), undefined, held), true);
});
