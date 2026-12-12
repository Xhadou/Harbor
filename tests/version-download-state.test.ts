// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { versionDownloadSession } from "../src/lib/updater/version-download-state.ts";

test("version downloads retain progress and completion while the page is closed", () => {
  const session = versionDownloadSession("1.0.2", "https://example.test/Harbor.dmg", "download");
  let notifications = 0;
  const unsubscribe = session.subscribe(() => {
    notifications += 1;
  });
  session.set({ phase: "downloading", progress: { received: 40, total: 100 } });
  unsubscribe();
  session.set({ progress: { received: 65, total: 100 } });
  assert.equal(notifications, 1);
  const reopened = versionDownloadSession("1.0.2", "https://example.test/Harbor.dmg", "download");
  assert.equal(reopened, session);
  assert.equal(reopened.snapshot().phase, "downloading");
  assert.equal(reopened.snapshot().progress.received, 65);
  session.set({ phase: "saved" });
  assert.equal(reopened.snapshot().phase, "saved");
  assert.equal(
    versionDownloadSession("1.0.3", "https://example.test/other.dmg", "download").snapshot().phase,
    "checking",
  );
});
