// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import { DEFAULT } from "../src/lib/settings/defaults.ts";
import { SECRET_SETTING_FIELDS } from "../src/lib/settings/secret-fields.ts";
import {
  DEVICE_SETTING_FIELDS,
  SEALED_SETTING_FIELDS,
  isPlainSyncedSetting,
  pickKnownSettings,
} from "../src/lib/layout-sync/settings-fields.ts";

const defaults = DEFAULT as unknown as Record<string, unknown>;

test("every listed device or sealed field is a real setting", () => {
  for (const field of [...DEVICE_SETTING_FIELDS, ...SEALED_SETTING_FIELDS]) {
    assert.ok(Object.hasOwn(defaults, field), `${field} is not in Settings`);
  }
});

test("no key, token or script travels in the readable settings section", () => {
  for (const field of SECRET_SETTING_FIELDS) assert.equal(isPlainSyncedSetting(field), false);
  for (const field of ["customJs", "customHtml", "webhooks", "iptvPlaylists"]) {
    assert.equal(isPlainSyncedSetting(field), false, field);
  }
});

test("a machine's own settings stay on it", () => {
  for (const field of ["mpvHwdec", "downloadDir", "audioDevice", "defaultProfileId", "uiScale"]) {
    assert.equal(isPlainSyncedSetting(field), false, field);
  }
});

test("everyday preferences do travel", () => {
  for (const field of ["theme", "preferredSubLangs", "autoSkipIntro", "hotkeys", "accountProvider"]) {
    assert.equal(isPlainSyncedSetting(field), true, field);
  }
});

test("incoming settings keep only known fields of the expected type", () => {
  const picked = pickKnownSettings(
    {
      autoSkipIntro: true,
      preferredSubLangs: "not-an-array",
      fieldFromTheFuture: 1,
      mpvHwdec: "videotoolbox",
      theme: DEFAULT.theme,
    },
    defaults,
    isPlainSyncedSetting,
  );
  assert.deepEqual(Object.keys(picked).sort(), ["autoSkipIntro", "theme"]);
});
