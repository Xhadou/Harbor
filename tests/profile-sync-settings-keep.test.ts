// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import { agreeSettings, keepUnsent } from "../src/lib/layout-sync/settings-agreed.ts";

const data = new Map<string, string>();
Object.assign(globalThis, {
  localStorage: {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, v),
    removeItem: (k: string) => void data.delete(k),
  },
});
const BASE = { skip: false, seek: 10, region: "US", hotkeys: { mute: "m" } };
const agree = (doc: Record<string, unknown>) => (data.clear(), agreeSettings("p1", doc));

test("a setting changed here stays when another device changed a different one", () => {
  agree(BASE);
  const mine = { ...BASE, seek: 30, hotkeys: { mute: "w" } };
  assert.deepEqual(keepUnsent("p1", mine, { ...BASE, skip: true }), { ...mine, skip: true });
});

test("a setting changed on both follows the account", () => {
  agree(BASE);
  assert.deepEqual(keepUnsent("p1", { ...BASE, seek: 30 }, { ...BASE, seek: 5 }), {
    ...BASE,
    seek: 5,
  });
});

test("a setting put back to its default here stays put back", () => {
  agree({ ...BASE, skip: true });
  const doc = { ...BASE, skip: true, region: "FR" };
  assert.deepEqual(keepUnsent("p1", BASE, doc), { ...BASE, region: "FR" });
});

test("without anything agreed the document is taken as it is", () => {
  data.clear();
  assert.deepEqual(keepUnsent("p1", { ...BASE, seek: 30 }, BASE), BASE);
});

test("a document cut short by 1.0.54 doesn't make this device forget what was agreed", () => {
  agree(BASE);
  agreeSettings("p1", { skip: true, region: "US" });
  const mine = { ...BASE, skip: true, seek: 30 };
  assert.deepEqual(keepUnsent("p1", mine, { ...BASE, skip: true, region: "FR" }), {
    ...mine,
    region: "FR",
  });
});

test("each profile has its own", () => {
  agree(BASE);
  assert.deepEqual(keepUnsent("p2", { ...BASE, seek: 30 }, BASE), BASE);
});
