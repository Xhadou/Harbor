import assert from "node:assert/strict";
import test from "node:test";
import { macSettingsBands, settingsBands } from "../src/views/settings/groups.ts";

test("a child's profile has neither the Storage nor the Data usage page", () => {
  const pages = (bands: unknown) => JSON.stringify(bands).match(/"(storage|usage)"/g) ?? [];
  for (const bands of [
    (kid: boolean) => settingsBands(kid),
    (kid: boolean) => macSettingsBands(true, kid),
  ]) {
    assert.deepEqual([...new Set(pages(bands(false)))].sort(), ['"storage"', '"usage"']);
    assert.deepEqual(pages(bands(true)), []);
  }
});
