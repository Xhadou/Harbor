// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

const LINE =
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.";

test("the Settings sync status says when something is too large to sync", () => {
  const header = read("src/views/settings/tv-panel/status-header.tsx");
  const at = header.indexOf("status.notSyncing > 0");
  assert.ok(at > 0, "the status header reads notSyncing");
  assert.ok(header.indexOf(JSON.stringify(LINE), at) > at, "and shows the line for it");
  // A failed sync is the more urgent message; this one stays until the document fits.
  assert.ok(header.indexOf("status.lastError") < at);
  assert.ok(read("src/lib/i18n/locales/ui-fallback.ts").includes(JSON.stringify(LINE)));
});
