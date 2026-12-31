// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import ts from "typescript";
import * as deviceOwner from "../src/lib/account/device-owner.ts";
import * as seal from "../src/lib/backup-seal.ts";
import { isSecretKey } from "../src/lib/secret-store.ts";

type BackupModule = typeof import("../src/lib/backup");

// Execute the real backup module with the native boundaries mocked so the
// restore picker can be exercised without Tauri or real file access.
function loadBackup(overrides: Record<string, unknown>): BackupModule {
  const empty = {};
  const mocks: Record<string, unknown> = {
    "@/lib/download-text": empty,
    "@/lib/settings/file-store": { writeSettingsFile: async () => {} },
    "@/lib/profile-sync/backup-payload": { buildSyncBackup: () => ({}) },
    "@/lib/profiles": { readAllProfilesIdentity: () => [] },
    "@/lib/active-profile-id": { activeProfileId: () => "local" },
    "@/lib/secret-store": { isSecretKey },
    "@/lib/storage-recovery": empty,
    "@/lib/layout-sync/restored-settings": {
      keepSettingsProgress: () => {},
      noteSettingsRestored: () => {},
    },
    "@/lib/removed-feature-keys": {
      isRemovedFeatureKey: () => false,
      REMOVED_FEATURES_PURGED_KEY: "harbor.removed-features.purged.v1",
    },
    "@/lib/local-library": empty,
    "@/lib/account/device-owner": deviceOwner,
    "@/lib/backup-seal": seal,
    ...overrides,
  };
  const source = readFileSync(new URL("../src/lib/backup.ts", import.meta.url), "utf8");
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  });
  const module = { exports: {} };
  new Function("require", "module", "exports", outputText)(
    (name: string) => {
      assert.ok(Object.hasOwn(mocks, name), `Unexpected native boundary: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
  );
  return module.exports as BackupModule;
}

test("restore picks through the native dialog with an extension filter", async () => {
  const opened: unknown[] = [];
  const read: string[] = [];
  const picked = "/home/player/Downloads/Harbor Backup/harbor-backup-2026-10-13.harbx";
  const backup = loadBackup({
    "@tauri-apps/plugin-dialog": {
      open: async (options: unknown) => {
        opened.push(options);
        return picked;
      },
    },
    "@tauri-apps/plugin-fs": {
      readTextFile: async (path: string) => {
        read.push(path);
        return '{"format":"harbor-backup"}';
      },
    },
  });

  assert.equal(await backup.pickBackupFile(), '{"format":"harbor-backup"}');
  assert.deepEqual(opened, [
    {
      multiple: false,
      directory: false,
      filters: [{ name: "Harbor backup", extensions: ["harbx", "json"] }],
    },
  ]);
  assert.deepEqual(read, [picked]);
});

test("cancelling the native picker reads nothing", async () => {
  let reads = 0;
  const backup = loadBackup({
    "@tauri-apps/plugin-dialog": { open: async () => null },
    "@tauri-apps/plugin-fs": {
      readTextFile: async () => {
        reads++;
        return "";
      },
    },
  });

  assert.equal(await backup.pickBackupFile(), null);
  assert.equal(reads, 0);
});

test("a file that cannot be read surfaces the failure", async () => {
  const backup = loadBackup({
    "@tauri-apps/plugin-dialog": { open: async () => "/missing.harbx" },
    "@tauri-apps/plugin-fs": {
      readTextFile: async () => {
        throw new Error("ENOENT");
      },
    },
  });

  await assert.rejects(() => backup.pickBackupFile(), /ENOENT/);
});

test("sealed entries open with their passphrase and with nothing else", async () => {
  const sealed = await seal.sealEntries(
    { "harbor.trakt.session.v1": "token-fixture" },
    "correct horse",
  );
  assert.doesNotMatch(JSON.stringify(sealed), /token-fixture/);
  assert.equal(seal.isSealedEntries(sealed), true);
  assert.deepEqual(await seal.openSealedEntries(sealed, "correct horse"), {
    "harbor.trakt.session.v1": "token-fixture",
  });
  await assert.rejects(seal.openSealedEntries(sealed, "wrong horse"), seal.WrongPassphraseError);
  // One changed character in the file is caught, not restored as garbage.
  const flipped = sealed.data[5] === "A" ? "B" : "A";
  const tampered = { ...sealed, data: sealed.data.slice(0, 5) + flipped + sealed.data.slice(6) };
  await assert.rejects(
    seal.openSealedEntries(tampered, "correct horse"),
    seal.WrongPassphraseError,
  );
  assert.equal(seal.isSealedEntries({ ...sealed, iterations: 1000 }), false);
});

test("a backup with sign-ins keeps them sealed, and Live TV restores without the passphrase", async () => {
  const backup = loadBackup({});
  const playlists = JSON.stringify([
    { id: "m", kind: "m3u", url: "https://lists.example/one.m3u" },
    { id: "x", kind: "xtream", xtream: { username: "u", password: "xtream-fixture" } },
  ]);
  const built = {
    format: "harbor-backup",
    version: 1,
    app: "test",
    exportedAt: "",
    sections: ["settings", "sessions", "apiKeys", "iptv", "iptvCredentials"] as const,
    data: {
      "harbor.settings": "{}",
      "harbor.trakt.session.v1": "token-fixture",
      "harbor.settings-secrets.v1.shared": '{"fields":{"tmdbKey":"tmdb-fixture"}}',
      "harbor.iptv.playlists.v1": playlists,
    },
  };
  await assert.rejects(
    backup.sealBackupCredentials({ ...built, sections: [...built.sections] }, null),
  );
  const file = JSON.stringify(
    await backup.sealBackupCredentials(
      { ...built, sections: [...built.sections] },
      "correct horse",
    ),
  );
  assert.doesNotMatch(file, /token-fixture|tmdb-fixture|xtream-fixture/);

  const parsed = backup.parseBackup(file);
  assert.ok(parsed.ok);
  if (!parsed.ok) return;
  assert.ok(parsed.backup.sealed);
  // Without the passphrase: everything else, Live TV's other playlists included.
  assert.deepEqual(Object.keys(parsed.backup.data).sort(), [
    "harbor.iptv.playlists.v1",
    "harbor.settings",
  ]);
  assert.deepEqual(
    JSON.parse(parsed.backup.data["harbor.iptv.playlists.v1"]).map((p: { id: string }) => p.id),
    ["m"],
  );
  await assert.rejects(
    backup.openBackupCredentials(parsed.backup, "wrong horse"),
    seal.WrongPassphraseError,
  );
  const opened = await backup.openBackupCredentials(parsed.backup, "correct horse");
  assert.equal(opened.sealed, undefined);
  assert.equal(opened.data["harbor.trakt.session.v1"], "token-fixture");
  assert.equal(opened.data["harbor.iptv.playlists.v1"], playlists);
});

test("a backup holding only sealed sign-ins is still a backup", async () => {
  const backup = loadBackup({});
  const file = JSON.stringify(
    await backup.sealBackupCredentials(
      {
        format: "harbor-backup",
        version: 1,
        app: "test",
        exportedAt: "",
        sections: ["sessions"],
        data: { "harbor.trakt.session.v1": "token-fixture" },
      },
      "correct horse",
    ),
  );
  const parsed = backup.parseBackup(file);
  assert.ok(parsed.ok);
  assert.equal(backup.sectionsHoldCredentials(["settings", "theme"]), false);
  assert.equal(backup.sectionsHoldCredentials(["settings", "apiKeys"]), true);
});

test("no kept secret is written as plain text, whichever profile it belongs to", async () => {
  const secrets: Record<string, string> = {
    "harbor.vault-key.v2.acct": "vault-fixture",
    "harbor.vault-password.v1.acct": "wrap-fixture",
    "harbor.profile-keys.v1.p_b": '{"tmdbKey":"own-key-fixture"}',
    "harbor.plugin.secret.v1.some.password": "plugin-fixture",
    "harbor.settings-secrets.v1.shared": "settings-fixture",
    "harbor.trakt.session.v1.p_a": "trakt-fixture",
    "harbor.added-later.v1": "unknown-fixture",
    "harbor.iptv.playlists.v1.p_a": JSON.stringify([
      { id: "m", kind: "m3u", url: "https://lists.example/one.m3u" },
      { id: "x", kind: "xtream", xtream: { username: "u", password: "xtream-fixture" } },
      { id: "g", kind: "m3u", url: "http://tv.example/get.php?username=u&password=link-fixture" },
      { id: "b", kind: "m3u", url: "https://u:basic-fixture@lists.example/two.m3u" },
    ]),
  };
  const held = globalThis.localStorage;
  const plain = new Map([["harbor.settings", "{}"]]);
  Object.defineProperty(globalThis, "localStorage", {
    configurable: true,
    value: {
      get length() {
        return plain.size;
      },
      key: (i: number) => [...plain.keys()][i] ?? null,
      getItem: (key: string) => plain.get(key) ?? null,
    },
  });
  try {
    const backup = loadBackup({
      "@/lib/secret-store": { isSecretKey, getAllSecrets: () => ({ ...secrets }) },
      "@/lib/local-library": { localLibraryReady: async () => {}, readLocalLibrary: () => ({}) },
    });
    const usual = JSON.stringify(
      await backup.sealBackupCredentials(
        await backup.buildBackup([...backup.DEFAULT_BACKUP_SECTIONS]),
        null,
      ),
    );
    assert.doesNotMatch(usual, /-fixture/);
    assert.match(usual, /one\.m3u/);

    const full = await backup.sealBackupCredentials(await backup.buildBackup(), "correct horse");
    assert.doesNotMatch(JSON.stringify(full), /-fixture/);
    const parsed = backup.parseBackup(JSON.stringify(full));
    assert.ok(parsed.ok);
    if (!parsed.ok) return;
    const { data } = await backup.openBackupCredentials(parsed.backup, "correct horse");
    for (const key of Object.keys(secrets)) {
      const travels = !/vault|added-later/.test(key);
      assert.equal(data[key], travels ? secrets[key] : undefined, key);
    }
  } finally {
    Object.defineProperty(globalThis, "localStorage", { configurable: true, value: held });
  }
});

test("restored settings replace the newer copy on disk, and only when there are some", async () => {
  const held = globalThis.localStorage;
  const plain = new Map([["harbor.settings", '{"_savedAt":9,"uiScale":1}']]);
  Object.defineProperty(globalThis, "localStorage", {
    configurable: true,
    value: { getItem: (key: string) => plain.get(key) ?? null },
  });
  const written: string[] = [];
  try {
    const backup = loadBackup({
      "@/lib/settings/file-store": {
        writeSettingsFile: async (content: string) => void written.push(content),
      },
      "@/lib/secret-store": {
        isSecretKey,
        setSecret() {},
        secretKeyForProfile: (key: string) => key,
        flushSecrets: async () => {},
      },
      "@/lib/storage-recovery": {
        setItemWithRecovery: (key: string, value: string) => !!plain.set(key, value),
      },
    });
    const file = { format: "harbor-backup", version: 1, app: "test", exportedAt: "" };
    await backup.applyBackup({
      ...file,
      sections: ["searchHistory"],
      data: { "harbor.search.recent": "[]" },
    });
    assert.deepEqual(written, []);
    const old = '{"_savedAt":3,"uiScale":0.9}';
    await backup.applyBackup({ ...file, sections: ["settings"], data: { "harbor.settings": old } });
    assert.deepEqual(written, [old]);
  } finally {
    Object.defineProperty(globalThis, "localStorage", { configurable: true, value: held });
  }
});

test("addresses with keys in them need the passphrase, wherever they are stored", async () => {
  const at = "https://addon.example.org/debrid=hidden-key";
  const plain = "https://open.example.org";
  const settings = {
    subFontSize: 41,
    webhooks: { discordUrl: "https://discord.example/hidden-hook", telegramUrl: "" },
  };
  const stored = new Map([
    ["harbor.settings", JSON.stringify(settings)],
    [
      "harbor.installed-addons.default",
      JSON.stringify([
        { id: "a", transportUrl: `${at}/manifest.json` },
        { id: "b", transportUrl: `${plain}/manifest.json` },
      ]),
    ],
    ["harbor.addonOrder", JSON.stringify([`${at}/manifest.json`])],
    ["harbor.addon_origins.v1", JSON.stringify({ [at]: "stremio" })],
    ["harbor.somewhere.else", JSON.stringify({ poster: `${at}/p.jpg`, home: `${plain}/x` })],
  ]);
  const before = new Map(stored);
  const held = globalThis.localStorage;
  Object.defineProperty(globalThis, "localStorage", {
    configurable: true,
    value: {
      get length() {
        return stored.size;
      },
      key: (i: number) => [...stored.keys()][i] ?? null,
      getItem: (key: string) => stored.get(key) ?? null,
    },
  });
  try {
    const backup = loadBackup({
      "@/lib/secret-store": {
        isSecretKey,
        getAllSecrets: () => ({}),
        setSecret() {},
        secretKeyForProfile: (key: string) => key,
        flushSecrets: async () => {},
      },
      "@/lib/local-library": {
        localLibraryReady: async () => {},
        readLocalLibrary: () => ({}),
        restoreLocalLibrary() {},
      },
      "@/lib/storage-recovery": {
        setItemWithRecovery: (key: string, value: string) => !!stored.set(key, value),
      },
    });
    const make = async (sections: Parameters<typeof backup.buildBackup>[0], pass: string | null) =>
      backup.sealBackupCredentials(await backup.buildBackup(sections), pass);

    const usual = await make([...backup.DEFAULT_BACKUP_SECTIONS], null);
    assert.doesNotMatch(JSON.stringify(usual), /hidden/);
    assert.equal(usual.sealed, undefined);
    assert.equal(usual.data["harbor.settings"], '{"subFontSize":41}');
    assert.equal(
      usual.data["harbor.somewhere.else"],
      JSON.stringify({ poster: "/p.jpg", home: `${plain}/x` }),
    );
    assert.ok(!Object.keys(usual.data).some((key) => key.includes("addon")));
    await assert.rejects(make(["settings", "webhooks"], null));
    await assert.rejects(make(["addons"], null));

    const all = await make(
      backup.BACKUP_SECTIONS.map((s) => s.key),
      "correct horse",
    );
    assert.doesNotMatch(JSON.stringify(all), /hidden/);
    const opened = await backup.openBackupCredentials(all, "correct horse");
    for (const [key, value] of before) assert.equal(opened.data[key], value, key);

    // One without the other.
    const some = await make(["settings", "addons"], "correct horse");
    assert.doesNotMatch(JSON.stringify(some), /hidden/);
    const { data } = await backup.openBackupCredentials(some, "correct horse");
    assert.equal(data["harbor.settings"], '{"subFontSize":41}');

    // Restored without them, the webhooks in use stay; with them, the file's come back.
    const own = { discordUrl: "https://discord.example/own", telegramUrl: "" };
    stored.set("harbor.settings", JSON.stringify({ subFontSize: 20, webhooks: own }));
    await backup.applyBackup(usual);
    assert.deepEqual(JSON.parse(stored.get("harbor.settings")!), {
      subFontSize: 41,
      webhooks: own,
    });
    await backup.applyBackup(opened);
    assert.deepEqual(JSON.parse(stored.get("harbor.settings")!), settings);
  } finally {
    Object.defineProperty(globalThis, "localStorage", { configurable: true, value: held });
  }
});
