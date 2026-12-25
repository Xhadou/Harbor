// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import {
  cutShort,
  repairSettings,
  settingsRepaired,
} from "../src/lib/layout-sync/settings-repair.ts";

const source = (path: string) => readFileSync(new URL(`../src/${path}`, import.meta.url), "utf8");

const DEFAULTS = { skip: false, region: "US", seek: 10, volume: 50, hotkeys: {}, avatar: null };
/** What the TV page kept of `v`. */
const tvCopy = (v: Record<string, unknown>) =>
  Object.fromEntries(
    Object.entries(v).filter(([, x]) => typeof x === "boolean" || typeof x === "string"),
  );

function mac(last: Record<string, unknown> | null) {
  const data = new Map<string, string>();
  if (last) data.set("harbor.tvsettings.v1.p1", JSON.stringify({ settings: last }));
  Object.assign(globalThis, {
    localStorage: {
      getItem: (k: string) => data.get(k) ?? null,
      setItem: (k: string, v: string) => void data.set(k, v),
    },
  });
}
const repair = (
  mine: Record<string, unknown>,
  doc: unknown,
  seen: boolean,
  agreed: Record<string, unknown>,
  queued = false,
) =>
  repairSettings("p1", mine, doc, DEFAULTS, {
    seen,
    queued,
    agreed: (v) => JSON.stringify(v) === JSON.stringify(agreed),
  });

const OLD = { ...DEFAULTS, skip: true, region: "GB", seek: 15, hotkeys: { mute: "q" } };
const CHANGED = { ...OLD, skip: false, region: "FR", seek: 30, hotkeys: { mute: "w" } };

test("nothing but the settings themselves answers for the settings section", () => {
  assert.doesNotMatch(source("views/settings/tv-panel/store.ts"), /registerSection|SectionDirty/);
  assert.match(source("lib/layout-sync/sections.ts"), /registerSection\("settings", plain/);
});

test("a document without its numbers and groups is cut short, a whole or older one is not", () => {
  assert.equal(cutShort(tvCopy(OLD), OLD), true);
  assert.equal(cutShort({}, OLD), true);
  assert.equal(cutShort(OLD, OLD), false);
  const { avatar: _, ...older } = OLD;
  assert.equal(cutShort(older, OLD), false);
});

test("changes the account never got stay, those put back to the default too", () => {
  const sent = tvCopy(OLD);
  mac(sent);
  assert.deepEqual(repair(CHANGED, sent, true, sent), {});
});

test("a change that waited to be sent when Harbor quit goes out as it is", () => {
  mac(tvCopy(OLD));
  assert.deepEqual(repair(CHANGED, OLD, true, OLD, true), {});
});

test("another device's cut-short document says nothing new", () => {
  const sent = tvCopy(OLD);
  mac(sent);
  assert.deepEqual(repair(CHANGED, { ...sent }, false, sent), {});
});

test("what only another device changed is taken, what was changed here stays", () => {
  mac(tvCopy(OLD));
  const mine = { ...OLD, region: "FR", seek: 30 };
  const theirs = { ...OLD, skip: false, volume: 80 };
  assert.deepEqual(repair(mine, theirs, false, tvCopy(OLD)), {
    skip: false,
    volume: 80,
    avatar: null,
  });
});

test("a switch put back to its default here is a change too", () => {
  mac(tvCopy(OLD));
  const taken = repair(CHANGED, { ...OLD, volume: 80 }, false, tvCopy(OLD));
  assert.deepEqual(taken, { volume: 80, avatar: null });
});

test("a document that never got past the TV page is taken in now", () => {
  const theirs = { ...DEFAULTS, region: "GB", seek: 15 };
  mac(tvCopy(theirs));
  const taken = repair({ ...DEFAULTS }, theirs, true, theirs);
  assert.equal(taken?.region, "GB");
  assert.equal(taken?.seek, 15);
});

test("it runs once, and not where the TV page never held anything", () => {
  const sent = tvCopy(OLD);
  mac(sent);
  assert.ok(repair(CHANGED, sent, true, sent));
  assert.ok(repair(CHANGED, sent, true, sent), "until it is written");
  settingsRepaired("p1");
  assert.equal(repair(CHANGED, sent, true, sent), null);
  mac(null);
  assert.equal(repair(CHANGED, OLD, false, OLD), null);
});

test("a group whose keys come in another order is the same group", () => {
  const last = { ...tvCopy(OLD), hotkeys: { mute: "q", full: "f" } };
  mac(last);
  const doc = { ...OLD, volume: 80, hotkeys: { mute: "e", full: "g" } };
  const mine = { ...OLD, hotkeys: { full: "f", mute: "q" } };
  assert.deepEqual(repair(mine, doc, false, last)?.hotkeys, doc.hotkeys);
});
