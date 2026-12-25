// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import type { Settings } from "../src/lib/settings/types.ts";

const data = new Map<string, string>();
globalThis.localStorage = {
  getItem: (key: string) => data.get(key) ?? null,
  setItem: (key: string, value: string) => void data.set(key, String(value)),
  removeItem: (key: string) => void data.delete(key),
  key: (i: number) => [...data.keys()][i] ?? null,
  get length() {
    return data.size;
  },
} as unknown as Storage;

const { DEFAULT } = await import("../src/lib/settings/defaults.ts");
const { configureLayoutStore, readSettingsFor, writeSettingsFor } =
  await import("../src/lib/layout-sync/store.ts");
const stored = (key: string) => JSON.parse(data.get(key) ?? "{}") as Partial<Settings>;

/** Mara is on screen and shares her settings with Two; Three has his own. */
function household() {
  data.clear();
  let live: Settings = { ...DEFAULT, region: "GB" };
  for (const key of ["harbor.settings.shared", "harbor.settings"]) {
    data.set(key, JSON.stringify(live));
  }
  data.set("harbor.settings.three", JSON.stringify({ ...DEFAULT, region: "FR" }));
  configureLayoutStore({
    activeProfileId: () => "mara",
    isLinked: (id) => id !== "three",
    readActive: () => live,
    writeActive: (patch) => void (live = { ...live, ...patch }),
  });
  return () => live;
}

test("settings shared with the profile on screen are changed there", () => {
  const live = household();
  assert.equal(writeSettingsFor("two", { autoSkipIntro: true }), true);
  assert.equal(live().autoSkipIntro, true);
  assert.equal(readSettingsFor("two")?.autoSkipIntro, true);
});

test("a profile's own settings change no other profile's", () => {
  const live = household();
  assert.equal(readSettingsFor("three")?.region, "FR");
  assert.equal(writeSettingsFor("three", { autoSkipIntro: true }), true);
  assert.equal(stored("harbor.settings.three").autoSkipIntro, true);
  assert.equal(stored("harbor.settings.three").region, "FR");
  assert.equal(stored("harbor.settings.shared").region, "GB");
  assert.equal(stored("harbor.settings").region, "GB", "the copy of the one on screen");
  assert.equal(live().autoSkipIntro, DEFAULT.autoSkipIntro);
});

test("whether another profile shares its settings is asked of that profile", () => {
  const source = readFileSync(new URL("../src/lib/settings.tsx", import.meta.url), "utf8");
  assert.doesNotMatch(source, /sourceRef\.current\.linked : true/);
});
