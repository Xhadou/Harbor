// Back-up files as the current app (src/lib/backup.ts) makes them, for the Swift port to restore, and
// the other way round: what the current app makes of a file the Swift port saved.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-backup-goldens.mjs
//
// The Swift tests only read backup-files.json; regenerate it here. backup-native.json is written by them
// (HARBOR_WRITE_FIXTURES=1 swift test --filter BackupFileTests) and only read here. All of it is made up.

import assert from "node:assert/strict";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const held = new Map();
globalThis.localStorage = {
  get length() {
    return held.size;
  },
  key: (i) => [...held.keys()][i] ?? null,
  getItem: (k) => held.get(k) ?? null,
  setItem: (k, v) => void held.set(k, String(v)),
  removeItem: (k) => void held.delete(k),
  clear: () => held.clear(),
};
globalThis.window ??= globalThis;
globalThis.addEventListener ??= () => {};
globalThis.dispatchEvent ??= () => true;
globalThis.__APP_VERSION__ = "1.0.53";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const fixtures = path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures");
const src = (p) => import(pathToFileURL(path.join(root, "src", p)).href);
const secrets = await src("lib/secret-store.ts");
const backup = await src("lib/backup.ts");
const { loadEffective } = await src("lib/settings/profile-store.ts");

const PASS = "a made-up passphrase é";
const A = "p_aaaa1111_bbbb11",
  B = "p_cccc2222_dddd22";
const put = (k, v) => localStorage.setItem(k, typeof v === "string" ? v : JSON.stringify(v));
const clear = () => {
  localStorage.clear();
  for (const k of Object.keys(secrets.getAllSecrets())) secrets.setSecret(k, null);
};
const roster = (activeId) => ({
  profiles: [
    { id: A, name: "Ada", color: "#aa0000", isPrimary: true, settingsLinked: true },
    { id: B, name: "Ben", color: "#00aa00", isPrimary: false, settingsLinked: false },
  ],
  activeId,
});

function fill() {
  clear();
  put("harbor.profiles.v1", roster(A));
  put("harbor.sync.idmap", { [A]: "sync-a", [B]: "sync-b" });
  put("harbor.settings.shared", {
    subFontSize: 41,
    autoSkipIntro: true,
    mpvQuality: "quality",
    tmdbKey: "",
    aFieldNobodyKnows: 1,
    homeRows: { order: ["x"], hidden: [] },
    _savedAt: 1700000000000,
    _savedSource: "harbor.settings.shared",
  });
  put("harbor.settings", {
    subFontSize: 41,
    autoSkipIntro: true,
    mpvQuality: "quality",
    tmdbKey: "",
    _savedAt: 1700000000000,
    _savedSource: "harbor.settings.shared",
  });
  put(`harbor.settings.${B}`, {
    subFontSize: 22,
    tmdbKey: "",
    _savedAt: 1700000000000,
    _savedSource: `harbor.settings.${B}`,
  });
  secrets.setSecret(
    "harbor.settings-secrets.v1.shared",
    JSON.stringify({ fields: { tmdbKey: "tmdb-of-ada", rdKey: "rd-of-ada" } }),
  );
  secrets.setSecret(
    "harbor.settings-secrets.v1.mirror",
    JSON.stringify({ fields: { tmdbKey: "tmdb-of-ada", rdKey: "rd-of-ada" } }),
  );
  secrets.setSecret(`harbor.profile-keys.v1.${B}`, JSON.stringify({ tmdbKey: "tmdb-of-ben" }));
  secrets.setSecret("harbor.vault-key.v2.acct", "the-key-to-everything");
  secrets.setSecret(
    `harbor.trakt.session.v1.${A}`,
    JSON.stringify({
      accessToken: "trakt-of-ada",
      refreshToken: "r",
      expiresAt: 1,
      username: "ada",
    }),
  );
  secrets.setSecret(
    `harbor.trakt.session.v1.${B}`,
    JSON.stringify({
      accessToken: "trakt-of-ben",
      refreshToken: "r",
      expiresAt: 1,
      username: "ben-longer-name",
    }),
  );
  const lists = (who) => [
    { id: "m1", name: "Open", url: "https://lists.example.org/open.m3u", kind: "m3u" },
    {
      id: "x1",
      name: "Closed",
      url: "https://x.example.org/get.php",
      kind: "xtream",
      xtream: { server: "https://x.example.org", username: who, password: `password-of-${who}` },
    },
  ];
  secrets.setSecret(`harbor.iptv.playlists.v1.${A}`, JSON.stringify(lists("ada")));
  put(`harbor.installed-addons.${A}`, [
    {
      id: "org.one",
      transportUrl: "https://one.example.org/manifest.json",
      installedAt: 1,
      name: "One",
      manifest: {
        id: "org.one",
        name: "One",
        version: "1.0.0",
        types: ["movie"],
        resources: ["stream"],
        catalogs: [],
      },
    },
    {
      id: "org.two",
      transportUrl: "https://two.example.org/manifest.json",
      installedAt: 2,
      name: "Two",
      manifest: {
        id: "org.two",
        name: "Two",
        version: "1.0.0",
        types: ["movie"],
        resources: ["stream"],
        catalogs: [],
      },
    },
  ]);
  put("harbor.addonOrder", [
    "https://two.example.org/manifest.json",
    "https://one.example.org/manifest.json",
  ]);
  put(`harbor.addons.disabled.${A}`, ["https://one.example.org/manifest.json"]);
  put(`harbor.watchlist.v1.${A}`, [
    {
      id: "tt0000001",
      type: "movie",
      name: "A film",
      poster: "https://p.example.org/1.jpg",
      addedAt: 1690000000000,
    },
  ]);
  put(`harbor.watchlist.v1.${B}`, [
    { id: "tt0000002", type: "series", name: "A show", addedAt: 1690000000001 },
  ]);
  put(`harbor.localcw.private.v1.${A}`, {
    tt0000001: { id: "tt0000001", t: 1695000000000, timeOffset: 60000 },
  });
  put(`harbor.manualwatched.v1.${A}`, ["tt0000003:1:1", "tt0000003:1:2"]);
  put(`harbor.manualwatched.at.v1.${A}`, { "tt0000003:1:1": 1694000000000 });
  put(`harbor.moviewatched.v1.${B}`, ["tt0000009"]);
  put(`harbor.search.recent.${A}`, ["a query"]);
  put("harbor.together.name", "Ada at home");
  put("harbor.pinnedcatalogs.v1", []);
}

async function make(sections, passphrase) {
  fill();
  const file = await backup.sealBackupCredentials(await backup.buildBackup(sections), passphrase);
  file.exportedAt = "2026-01-02T03:04:05.000Z";
  return JSON.stringify(file, null, 2);
}

const all = [...backup.ALL_SECTION_KEYS];
const files = {
  usual: await make([...backup.DEFAULT_BACKUP_SECTIONS], null),
  everything: await make(all, PASS),
  // Without the list of profiles the entries of all of them collapse onto the one that is on.
  noProfiles: await make(
    all.filter((k) => k !== "profiles" && k !== "other"),
    PASS,
  ),
  onlySettings: await make(["settings"], null),
};
// Up to 1.3.1 the addons were saved in the open.
fill();
const before = await backup.buildBackup([...backup.DEFAULT_BACKUP_SECTIONS, "addons"]);
before.exportedAt = "2026-01-02T03:04:05.000Z";
files.before = JSON.stringify(before, null, 2);
// The oldest files: no list of parts, nothing sealed, keys in the settings themselves.
fill();
const old = await backup.buildBackup(all);
const settings = JSON.parse(old.data["harbor.settings.shared"]);
old.data["harbor.settings.shared"] = JSON.stringify({ ...settings, tmdbKey: "tmdb-in-the-open" });
for (const k of Object.keys(old.data))
  if (k.startsWith("harbor.settings-secrets.")) delete old.data[k];
delete old.sections;
delete old.sync;
files.old = JSON.stringify(old);

const sections = Object.fromEntries(
  [
    "harbor.settings",
    "harbor.settings-secrets.v1.mirror",
    "harbor.pageRows.home",
    "harbor.discover.libImported",
    "harbor.discover.x",
    "harbor.addons.disabled.default",
    "harbor.addon_origins.v1",
    "harbor.iptv.playlists.v1",
    "harbor.localcw.private.v1.default",
    "harbor.resume.private.v1.default",
    "harbor.cw.dismissed.private.v1.default",
    "harbor.manualwatched.at.v1.default",
    "harbor.collections.default",
    "harbor.queue.v2.profile.default",
    "harbor.player.chrome.profiles.v1",
    "harbor.profile-keys.v1.default",
    "harbor.newEpisodes.dismissed.default",
    "harbor.trakt.session.v1.default",
    "harbor.lastfm.v1.apiKey",
    "harbor.together.name",
  ].map((k) => [k, backup.sectionOf(k)]),
);
const problems = Object.fromEntries(
  [
    "",
    "[1]",
    "3",
    "{}",
    '{"format":"harbor-backup"}',
    '{"format":"harbor-backup","data":{}}',
    '{"format":"harbor-backup","data":{"harbor.auth":"x"}}',
  ].map((t) => {
    const r = backup.parseBackup(t);
    return [t, r.ok ? null : r.error];
  }),
);
writeFileSync(
  path.join(fixtures, "backup-files.json"),
  `${JSON.stringify({ passphrase: PASS, sections, problems, files }, null, 1)}\n`,
);

// ---- The other way: a file of the Swift app, restored by the current one onto a profile with an id of its own.
const native = path.join(fixtures, "backup-native.json");
if (existsSync(native)) {
  const { passphrase, file } = JSON.parse(readFileSync(native, "utf8"));
  clear();
  put("harbor.profiles.v1", roster(A));
  const parsed = backup.parseBackup(file);
  assert.equal(parsed.ok, true);
  await assert.rejects(backup.openBackupCredentials(parsed.backup, "another passphrase"));
  await backup.applyBackup(await backup.openBackupCredentials(parsed.backup, passphrase));
  const kept = (k) => JSON.parse(localStorage.getItem(k) ?? "null");
  const now = loadEffective(A, true);
  assert.equal(now.subFontSize, 47);
  assert.equal(now.tmdbKey, "tmdb-native");
  assert.equal(now.mpvQuality, "quality");
  assert.deepEqual([now.homeRows.order, now.homeRows.hidden], [["a"], ["b"]]);
  assert.deepEqual(
    kept(`harbor.installed-addons.${A}`).map((a) => [a.id, a.transportUrl, a.name]),
    [
      ["org.one", "https://one.example.org/manifest.json", "One"],
      ["org.two", "https://two.example.org/manifest.json", "Two"],
    ],
  );
  assert.deepEqual(kept("harbor.addonOrder"), [
    "https://one.example.org/manifest.json",
    "https://two.example.org/manifest.json",
  ]);
  assert.deepEqual(kept(`harbor.addons.disabled.${A}`), ["https://two.example.org/manifest.json"]);
  assert.equal(kept(`harbor.watchlist.v1.${A}`)[0].id, "tt0000001");
  assert.equal(kept(`harbor.localcw.private.v1.${A}`).tt0000001.t, 1695000000000);
  assert.deepEqual(kept(`harbor.manualwatched.v1.${A}`), ["tt0000003:1:1"]);
  assert.equal(kept(`harbor.manualwatched.at.v1.${A}`)["tt0000003:1:1"], 1694000000000);
  assert.deepEqual(kept(`harbor.search.recent.${A}`), ["a query"]);
  assert.equal(JSON.parse(secrets.getSecret(`harbor.trakt.session.v1.${A}`)).username, "nat");
  // The primary takes the copy without an owner over at its first look (account-signins.ts adoptDeviceWide).
  const list = JSON.parse(secrets.getSecret("harbor.iptv.playlists.v1"));
  assert.equal(list.length, 2);
  assert.equal(list[1].xtream.password, "password-native");
  console.log("the current app restores the native file");
}
