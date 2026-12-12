import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { ISSUES_URL, REPO_URL, RELEASES_URL } from "../src/lib/updater/release-links.ts";

test("changelog downloads use the in-app installer controls", () => {
  for (const path of ["rollback-row/version-item.tsx", "rollback-row/version-notes-modal.tsx"]) {
    const source = readFileSync(new URL(`../src/views/settings/${path}`, import.meta.url), "utf8");
    assert.match(source, /VersionDownloadButton/);
    assert.doesNotMatch(source, /onClick=\{\(\) => openUrl\(url\)\}/);
  }
});

test("rollback release actions open the official repository", () => {
  assert.equal(RELEASES_URL, "https://github.com/Xhadou/Harbor/releases");

  for (const path of [
    "rollback-row.tsx",
    "rollback-row/version-item.tsx",
    "rollback-row/version-notes-modal.tsx",
  ]) {
    const source = readFileSync(new URL(`../src/views/settings/${path}`, import.meta.url), "utf8");
    assert.match(source, /import \{ RELEASES_URL \} from "@\/lib\/updater\/release-links"/);
    assert.match(source, /openUrl\(RELEASES_URL\)/);
    assert.doesNotMatch(source, /github\.com\/harborstremio\/harbor\/releases/i);
  }
});

test("report, source and pull-request links open this project's repository", () => {
  assert.equal(REPO_URL, "https://github.com/Xhadou/Harbor");
  assert.equal(ISSUES_URL, `${REPO_URL}/issues/new`);
  for (const path of [
    "components/mobile-notice.tsx",
    "views/play-picker/auto-exhausted-modal.tsx",
    "views/settings/build-feedback.tsx",
    "views/settings/advanced-panel/web-build-banner.tsx",
    "views/settings/language-panel/discovery-tab.tsx",
    "views/settings/bug-report/contributor-card.tsx",
    "views/settings/bug-report/success-card.tsx",
  ]) {
    const source = readFileSync(new URL(`../src/${path}`, import.meta.url), "utf8");
    assert.doesNotMatch(source, /harborstremio/i, path);
    assert.match(source, /REPO_URL|ISSUES_URL/, path);
  }
});
