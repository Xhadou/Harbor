import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import * as githubFormat from "../src/lib/updater/github-release-format.ts";
import { installerMode } from "../src/lib/updater/installer-plan.ts";
import * as releaseLinks from "../src/lib/updater/release-links.ts";

type Raw = githubFormat.GithubRelease;

const BASE = "https://github.com/Xhadou/Harbor/releases";
const exeUrl = (v: string) => `${BASE}/download/win-v${v}/harbor-v${v}-windows-x64.exe`;

function release(tag: string, names: string[], more: Partial<Raw> = {}): Raw {
  const assets = names.map((name, i) => ({
    name,
    browser_download_url: `${BASE}/download/${tag}/${name}`,
    size: 100 + i,
  }));
  return { tag_name: tag, body: `- Notes of ${tag}`, published_at: "2027-01-02", assets, ...more };
}

const windows = (v: string) =>
  release(`win-v${v}`, [`harbor-v${v}-windows-x64.exe`, `harbor-v${v}-windows-x64.exe.sig`]);
const mac = (v: string) =>
  release(`v${v}`, [`harbor-v${v}-macos-arm64.app.tar.gz`, `harbor-v${v}-macos-arm64.dmg`]);

const ALL: Raw[] = [
  release("win-feed", ["latest.json"]),
  windows("1.2.0"),
  mac("1.1.0"),
  release("tv-v9.0.0", ["harbor-tv-v9.0.0.apk"]),
  windows("1.0.55"),
  mac("1.0.54"),
];

// Runs a module of the updater as the given computer would, with nothing real behind it.
function load<T>(file: string, mocks: Record<string, unknown>, globals: Record<string, unknown>) {
  const source = readFileSync(
    new URL(`../src/lib/updater/${file}.ts`, import.meta.url),
    "utf8",
  ).replaceAll("import.meta.env.DEV", "false");
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  });
  const module = { exports: {} };
  const require = (name: string) => {
    assert.ok(Object.hasOwn(mocks, name), `Unexpected import: ${name}`);
    return mocks[name];
  };
  new Function("require", "module", "exports", ...Object.keys(globals), outputText)(
    require,
    module,
    module.exports,
    ...Object.values(globals),
  );
  return module.exports as T;
}

function memoryStorage() {
  const data = new Map<string, string>();
  return {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, v),
    removeItem: (k: string) => void data.delete(k),
  };
}

function computer(os: "windows" | "macos", options: { releases?: Raw[]; installed?: string } = {}) {
  const events: string[] = [];
  const localStorage = memoryStorage();
  const platform = {
    isHarborDesktop: () => true,
    isMacDesktop: () => os === "macos",
    isWindowsDesktop: () => os === "windows",
  };
  const urls: string[] = [];
  const safeFetch = {
    safeFetch: async (url: string) => {
      urls.push(url);
      return {
        ok: true,
        status: 200,
        headers: new Headers(),
        json: async () => options.releases ?? ALL,
      };
    },
  };
  const shared = {
    "@/lib/platform": platform,
    "@/lib/safe-fetch": safeFetch,
    "./github-release-format": githubFormat,
  };
  const history = load<typeof import("../src/lib/updater/github-releases")>(
    "github-releases",
    shared,
    { localStorage },
  );
  const versions = load<typeof import("../src/lib/updater/versions")>(
    "versions",
    { ...shared, "./github-releases": history },
    { __APP_VERSION__: "1.0.54" },
  );
  const native = {
    version: "1.2.0",
    download: async () => {},
    close: async () => {},
    install: async () => void events.push("install"),
  };
  const exits = {
    "./save-before-exit": {
      saveBeforeExit: async () => {
        await new Promise((resolve) => setImmediate(resolve));
        events.push("saved");
      },
    },
    "@tauri-apps/api/core": { invoke: async (name: string) => void events.push(name) },
    "@tauri-apps/plugin-process": { relaunch: async () => void events.push("relaunch") },
  };
  const updater = load<typeof import("../src/lib/updater/use-update")>(
    "use-update",
    {
      ...shared,
      react: { useSyncExternalStore: (_: unknown, snapshot: () => unknown) => snapshot() },
      "@/lib/context-review": { isContextReview: () => false },
      "@/lib/i18n": { t: (s: string) => s },
      "@/lib/usage/counted": { noteUse: () => {} },
      "@/lib/window": { openUrl: (url: string) => void events.push(`open ${url}`) },
      "./channel": { selectedUpdateChannel: () => "stable", UPDATE_CHANNEL_KEY: "channel" },
      "./native-check": { check: async () => native },
      "./github-update": load("github-update", shared, {}),
      "./release-links": {
        ...releaseLinks,
        RELEASES_URL: releaseLinks.releasesUrl(os === "windows"),
      },
      "./install-steps": load("install-steps", { ...shared, ...exits }, {}),
      "./switch-lock": load("switch-lock", {}, {}),
      "@tauri-apps/api/app": { getVersion: async () => options.installed ?? "1.0.54" },
      "@tauri-apps/plugin-os": {
        platform: () => os,
        arch: () => (os === "windows" ? "x86_64" : "aarch64"),
      },
    },
    {
      __APP_VERSION__: "1.0.54",
      localStorage,
      window: { __TAURI_INTERNALS__: {}, addEventListener() {}, setInterval() {} },
    },
  );
  return { events, history, localStorage, updater, urls, versions };
}

test("an installer under either name is the Windows one", () => {
  for (const name of ["harbor", "loaf"])
    assert.ok(githubFormat.WINDOWS_INSTALLER.test(`${name}-v1.5.0-windows-x64.exe`));
  for (const name of ["harbor-v1.5.0-windows-x64.exe.sig", "Loaf-iPhone-1.5.0.ipa"])
    assert.ok(!githubFormat.WINDOWS_INSTALLER.test(name));
});

// The old address keeps answering after a rename, with the new name in everything it says.
test("an installed Windows app still finds updates once the project is renamed", async () => {
  for (const file of ["harbor-v1.2.0-windows-x64.exe", "loaf-v1.2.0-windows-x64.exe"]) {
    const url = `https://github.com/Xhadou/Loaf/releases/download/win-v1.2.0/${file}`;
    const releases = [release("win-v1.2.0", [file])];
    releases[0].assets![0].browser_download_url = url;
    const { updater, versions } = computer("windows", { releases });
    await updater.checkForUpdate(true);
    assert.equal(updater.useUpdate().status, "available", file);
    assert.equal(updater.useUpdate().version, "1.2.0");
    const [entry] = await versions.fetchVersionHistory();
    assert.equal(entry.version, "1.2.0");
  }
});

test("Windows lists only Windows releases, each with its installer", async () => {
  const { versions, urls } = computer("windows");
  const list = await versions.fetchVersionHistory();
  assert.deepEqual(
    list.map((entry) => entry.version),
    ["1.2.0", "1.0.55"],
  );
  assert.equal(versions.installerUrl(list[0]), exeUrl("1.2.0"));
  assert.equal(installerMode(list[0], { tauri: true, mac: false, windows: true }), "download");
  assert.match(urls[0], /per_page=100$/);
});

test("the Mac never lists a Windows release or the Windows feed", async () => {
  const { versions, urls } = computer("macos");
  const list = await versions.fetchVersionHistory();
  assert.deepEqual(
    list.map((entry) => entry.version),
    ["1.1.0", "1.0.54"],
  );
  assert.ok(list.every((entry) => versions.installerUrl(entry)?.endsWith(".dmg")));
  assert.match(urls[0], /per_page=100$/);
});

test("release notes come from this computer's release when both share a number", async () => {
  const releases = [mac("1.0.60"), windows("1.0.60")];
  for (const [os, tag] of [
    ["windows", "win-v1.0.60"],
    ["macos", "v1.0.60"],
  ] as const) {
    const note = await computer(os, { releases }).history.githubReleaseNote("1.0.60");
    assert.equal(note?.intro ?? note?.sections?.[0].items[0], `Notes of ${tag}`);
  }
});

test("Windows is offered the newest Windows release and the Mac the newest Mac one", async () => {
  const win = computer("windows").updater;
  await win.checkForUpdate(true);
  assert.equal(win.useUpdate().version, "1.2.0");
  assert.equal(win.useUpdate().notes, "- Notes of win-v1.2.0");
  assert.equal(win.useUpdate().size, 100);

  const onMac = computer("macos").updater;
  await onMac.checkForUpdate(true);
  assert.equal(onMac.useUpdate().version, "1.1.0");
});

test("a computer whose own releases are not newer is up to date", async () => {
  const win = computer("windows", { releases: [mac("9.0.0"), windows("1.0.54")] }).updater;
  await win.checkForUpdate(true);
  assert.equal(win.useUpdate().status, "uptodate");

  const onMac = computer("macos", { releases: [windows("9.0.0"), mac("1.0.54")] }).updater;
  await onMac.checkForUpdate(true);
  assert.equal(onMac.useUpdate().status, "uptodate");
});

test("a Windows release that is still missing its installer is not offered", async () => {
  const releases = [release("win-v2.0.0", ["harbor-v2.0.0-windows-source.tar"]), windows("1.0.55")];
  const { updater } = computer("windows", { releases });
  await updater.checkForUpdate(true);
  assert.equal(updater.useUpdate().version, "1.0.55");
});

test("getting it by hand on Windows leads to Windows releases only", async () => {
  const offered = computer("windows");
  await offered.updater.checkForUpdate(true);
  await offered.updater.openManualDownload();
  assert.deepEqual(offered.events, [`open ${exeUrl("1.2.0")}`]);

  const failed = computer("windows");
  failed.localStorage.setItem("harbor.update.pending", JSON.stringify({ version: "1.2.0" }));
  failed.updater.startUpdateWatcher();
  for (let i = 0; i < 20; i++) await new Promise((resolve) => setImmediate(resolve));
  assert.equal(failed.updater.useUpdate().installFailed, true);
  await failed.updater.openManualDownload();
  assert.deepEqual(failed.events, [`open ${BASE}/tag/win-v1.2.0`]);

  const nothing = computer("windows");
  await nothing.updater.openManualDownload();
  assert.deepEqual(nothing.events, [`open ${BASE}?q=windows&expanded=true`]);
});

test("on Windows everything is saved before the installer ends Loaf", async () => {
  for (const os of ["windows", "macos"] as const) {
    const releases = [windows("1.2.0"), mac("1.2.0")];
    const { updater, events } = computer(os, { releases });
    await updater.checkForUpdate(true);
    await updater.downloadUpdate();
    await updater.installUpdate();
    const saved = os === "windows" ? ["saved"] : [];
    assert.deepEqual(events, [
      "close_aux_windows",
      ...saved,
      "stop_stremio_sidecar",
      "install",
      os === "windows" ? "relaunch" : "app_update_relaunch",
    ]);
  }
});

test("saving before Loaf ends tells the page it is going, and waits for the servers", async () => {
  const events: string[] = [];
  let finish = () => {};
  let signInsSaved = false;
  let usageSaved = false;
  const { saveBeforeExit } = load<typeof import("../src/lib/updater/save-before-exit")>(
    "save-before-exit",
    {
      "@/lib/secret-store": {
        flushSecrets: async () => void (signInsSaved = true),
      },
      "@/lib/usage/desk": { flushUsage: async () => void (usageSaved = true) },
      "@/views/player/hooks/use-stremio-sync": {
        flushCloudSync: () => new Promise<void>((resolve) => (finish = resolve)),
      },
      "@/lib/torrent/local-engine": {
        flushPendingTorrentRemovals: async () => {
          throw new Error("offline");
        },
      },
      "@/lib/profile-sync/sealed-section": { sealWaiting: async () => void events.push("sealed") },
      "@/lib/profile-sync/scheduler": { sendQueued: async () => void events.push("sent") },
    },
    { window: { dispatchEvent: (event: Event) => void events.push(event.type) } },
  );
  const done = saveBeforeExit().then(() => events.push("done"));
  await new Promise((resolve) => setImmediate(resolve));
  // The resume point is written as the page goes, then sealed, then sent.
  assert.deepEqual(events, ["pagehide", "sealed", "sent"]);
  assert.ok(signInsSaved);
  assert.ok(usageSaved);
  finish();
  await done;
  assert.equal(events.at(-1), "done");
});

test("closing Loaf on Windows saves as the installer does", () => {
  const app = readFileSync(new URL("../src/App.tsx", import.meta.url), "utf8");
  const closing = app.slice(app.indexOf('listen("harbor://app-closing"'));
  assert.match(closing.slice(0, 500), /isWindowsDesktop\(\)[\s\S]*saveBeforeExit\(\)/);
});
