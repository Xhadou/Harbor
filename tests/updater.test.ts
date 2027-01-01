// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import ts from "typescript";
import * as githubFormat from "../src/lib/updater/github-release-format.ts";
import * as releaseLinks from "../src/lib/updater/release-links.ts";

type Updater = typeof import("../src/lib/updater/use-update");
type Channels = typeof import("../src/lib/updater/channel");
type EditionSwitch = typeof import("../src/lib/updater/edition-switch");
type EditionNotice = typeof import("../src/lib/updater/edition-notice");
type BackupModule = typeof import("../src/lib/backup");

// Execute the real store with mocked native boundaries. No network requests,
// app installs, real storage writes, or existing subtitle-test helpers.
function load<T>(
  path: string,
  mocks: Record<string, unknown>,
  globals: Record<string, unknown>,
): T {
  const source = readFileSync(new URL(`../${path}`, import.meta.url), "utf8").replaceAll(
    "import.meta.env.DEV",
    String(globals.__DEV__ === true),
  );
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  });
  const module = { exports: {} };
  const require = (name: string) => {
    assert.ok(Object.hasOwn(mocks, name), `Unexpected native boundary: ${name}`);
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

function storage() {
  const data = new Map<string, string>();
  return {
    get length() {
      return data.size;
    },
    key: (i: number) => [...data.keys()][i] ?? null,
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => {
      data.set(k, v);
    },
    removeItem: (k: string) => {
      data.delete(k);
    },
  };
}

function deferred<T>() {
  let resolve!: (value: T) => void;
  let reject!: (reason: Error) => void;
  const promise = new Promise<T>((yes, no) => {
    resolve = yes;
    reject = no;
  });
  return { promise, resolve, reject };
}

function harness(
  options: {
    beta?: boolean;
    platform?: string;
    version?: string;
    dev?: boolean;
    contextReview?: boolean;
    versions?: { beta?: string | null; stable?: string | null };
    stableFailure?: boolean;
  } = {},
) {
  const localStorage = storage();
  localStorage.setItem("harbor.settings", JSON.stringify({ betaUpdates: !!options.beta }));
  const calls = {
    headers: [] as unknown[],
    fetchHeaders: [] as unknown[],
    fetchUrls: [] as string[],
    nativeFetchUrls: [] as string[],
    download: 0,
    install: 0,
    close: 0,
    relaunch: 0,
    manual: 0,
    manualUrls: [] as string[],
  };
  const config = {
    writable: true,
    raw: null as unknown,
    status: 200,
    nativeRaw: null as unknown,
    nativeMissing: false,
    nativeWait: null as Promise<void> | null,
    downloadWait: null as Promise<void> | null,
    installPreparation: null as (() => void) | null,
    signatureFailure: false,
    nativeFailures: 0,
    noArchive: false,
    downloadOptions: null as unknown,
    installFailure: false,
    relaunchFailure: false,
  };
  const recovery = {
    setItemWithRecovery: (key: string, value: string) => {
      if (!config.writable) return false;
      localStorage.setItem(key, value);
      return true;
    },
  };
  const channel = load<Channels>(
    "src/lib/updater/channel.ts",
    { "@/lib/storage-recovery": recovery },
    { localStorage },
  );
  const handle = {
    version: "0.9.123",
    body: "Test fixes",
    get rawJson() {
      return config.nativeRaw ?? config.raw;
    },
    async close() {
      calls.close++;
    },
    async download(onEvent?: (event: unknown) => void, options?: unknown) {
      onEvent?.({ event: "Started", data: { contentLength: 200 } });
      onEvent?.({ event: "Progress", data: { chunkLength: 50 } });
      config.downloadOptions = options ?? null;
      calls.download++;
      if (config.downloadWait) await config.downloadWait;
      if (config.signatureFailure) throw new Error("Signature verification failed");
    },
    async install() {
      if (config.installFailure) throw new Error("Read-only file system");
      calls.install++;
    },
  };
  const githubPlatform = options.platform ?? "linux-x86_64";
  const githubAssets = (tag: string, version: string) => {
    const base = `https://github.com/Xhadou/Harbor/releases/download/${tag}/`;
    if (githubPlatform.startsWith("linux")) {
      const name = `harbor_${version}_amd64.deb`;
      return [{ name, browser_download_url: `${base}${name}`, size: 10 }];
    }
    if (githubPlatform.startsWith("darwin")) {
      const arch = githubPlatform.endsWith("aarch64") ? "aarch64" : "x64";
      const name = `Harbor_${version}_${arch}.dmg`;
      const archive = `harbor-${tag}-macos-arm64.app.tar.gz`;
      return [
        { name, browser_download_url: `${base}${name}`, size: 9 },
        { name: archive, browser_download_url: `${base}${archive}`, size: 7 },
      ];
    }
    return [];
  };
  const githubUpdate = load<typeof import("../src/lib/updater/github-update")>(
    "src/lib/updater/github-update.ts",
    {
      "@/lib/safe-fetch": {
        safeFetch: async () => ({
          ok: config.status === 200,
          status: config.status,
          json: async () =>
            options.versions
              ? Object.entries(options.versions)
                  .filter(([, version]) => version)
                  .map(([channel, version]) => {
                    const tag = `v${version}-${channel}`;
                    return { tag_name: tag, assets: githubAssets(tag, version) };
                  })
              : config.nativeMissing
                ? []
                : [{ tag_name: "v0.9.123", assets: githubAssets("v0.9.123", "0.9.123") }],
        }),
      },
      "./github-release-format": githubFormat,
    },
    {},
  );
  const lock = load("src/lib/updater/switch-lock.ts", {}, {});
  const nativeCore = {
    async invoke(command: string) {
      if (command !== "app_update_relaunch") {
        config.installPreparation?.();
        return;
      }
      if (config.relaunchFailure) throw new Error("spawn failed");
      calls.relaunch++;
    },
  };
  const platformModule = {
    isHarborDesktop: () => githubPlatform.startsWith("darwin"),
    isMacDesktop: () => githubPlatform.startsWith("darwin"),
    isWindowsDesktop: () => false,
  };
  const steps = load(
    "src/lib/updater/install-steps.ts",
    {
      "@/lib/platform": platformModule,
      "@tauri-apps/api/core": nativeCore,
      "@tauri-apps/plugin-process": {
        async relaunch() {
          calls.relaunch++;
        },
      },
    },
    { setTimeout: (fn: () => void) => fn() },
  );
  const updaterMocks: Record<string, unknown> = {
    "@/lib/context-review": { isContextReview: () => options.contextReview === true },
    react: { useSyncExternalStore: (_subscribe: unknown, snapshot: () => unknown) => snapshot() },
    "./switch-lock": lock,
    "./install-steps": steps,
    "./native-check": {
      async check(init: unknown) {
        calls.headers.push(init);
        if (config.nativeWait) await config.nativeWait;
        if (config.nativeFailures > 0) {
          config.nativeFailures--;
          throw new Error("error sending request");
        }
        if (config.noArchive) return null;
        if (options.versions) {
          const beta = Boolean(
            (init as { headers?: Record<string, string> } | undefined)?.headers?.[
              "x-harbor-channel"
            ] === "beta",
          );
          const version = beta ? options.versions.beta : options.versions.stable;
          if (!version) {
            if (!beta && options.stableFailure) throw new Error("stable check failed");
            return null;
          }
          return { ...handle, version };
        }
        return config.nativeMissing ? null : handle;
      },
    },
    "@/lib/usage/counted": { noteUse: () => {} },
    "@tauri-apps/plugin-http": {
      async fetch(url: string) {
        calls.nativeFetchUrls.push(url);
        if (config.nativeWait) await config.nativeWait;
        return {
          ok: config.status >= 200 && config.status < 300,
          status: config.status,
          async json() {
            return config.raw;
          },
        };
      },
    },
    "@/lib/safe-fetch": {
      async safeFetch(url: string, init: { headers?: unknown } = {}) {
        calls.fetchUrls.push(url);
        calls.fetchHeaders.push(init.headers);
        if (config.nativeWait) await config.nativeWait;
        return {
          ok: config.status >= 200 && config.status < 300,
          status: config.status,
          async json() {
            return config.raw;
          },
        };
      },
    },
    "@/lib/config/endpoints": { HARBOR_API_BASE: "https://example.test" },
    "@/lib/platform": platformModule,
    "@tauri-apps/plugin-os": {
      platform: () => (githubPlatform.startsWith("darwin") ? "macos" : "linux"),
      arch: () => githubPlatform.split("-")[1],
    },
    "@/lib/i18n": { t: (s: string) => s },
    "./github-update": githubUpdate,
    "./release-links": releaseLinks,
    "./channel": channel,
    "@tauri-apps/api/app": {
      async getVersion() {
        return options.version ?? "0.9.121";
      },
    },
    "@/lib/window": {
      openUrl(url: string) {
        calls.manual++;
        calls.manualUrls.push(url);
      },
    },
  };
  const updaterGlobals: Record<string, unknown> = {
    __DEV__: options.dev,
    __APP_VERSION__: "1.0.1",
    localStorage,
    window: {
      __TAURI_INTERNALS__: {},
      location: { search: "" },
      addEventListener() {},
      setInterval() {},
    },
    navigator: { userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)" },
    fetch: async (url: string, init: { headers?: unknown }) => {
      calls.fetchUrls.push(url);
      calls.fetchHeaders.push(init.headers);
      if (config.nativeWait) await config.nativeWait;
      return {
        ok: config.status >= 200 && config.status < 300,
        status: config.status,
        async json() {
          return config.raw;
        },
      };
    },
    AbortSignal: {}, // Older supported WebViews have no AbortSignal.timeout.
    setTimeout: (fn: () => void, ms: number) => {
      if (ms === 600) fn();
      return 0;
    },
  };
  const updater = load<Updater>("src/lib/updater/use-update.ts", updaterMocks, updaterGlobals);
  const opened = (appVersion = "1.0.1") => {
    const notice = load<EditionNotice>(
      "src/lib/updater/edition-notice.ts",
      {
        ...updaterMocks,
        "./use-update": updater,
        "@/lib/onboarding": {
          parseOnboardingFlags: (raw: string | null) => ({ onboarded: raw === "onboarded" }),
        },
      },
      { ...updaterGlobals, __APP_VERSION__: appVersion },
    );
    notice.readEditionNotice();
    return notice;
  };
  const notice = opened();
  const edition = load<EditionSwitch>(
    "src/lib/updater/edition-switch.ts",
    { ...updaterMocks, "./use-update": updater, "./edition-notice": notice },
    updaterGlobals,
  );
  return {
    updater,
    channel,
    localStorage,
    recovery,
    config,
    calls,
    githubUpdate,
    edition,
    notice,
    opened,
  };
}

const mac = () => harness({ platform: "darwin-aarch64" });

test("development builds leave installed-release update state untouched", async () => {
  for (const channel of ["stable", "beta"] as const) {
    const h = harness({ dev: true, beta: channel === "beta" });
    const pending = JSON.stringify({ version: "999.0.0", channel });
    h.localStorage.setItem("harbor.update.pending", pending);
    h.updater.startUpdateWatcher();
    await h.updater.checkForUpdate(true);
    await h.updater.downloadUpdate();
    await h.updater.installUpdate();
    await new Promise((resolve) => setImmediate(resolve));
    assert.deepEqual(h.calls.headers, []);
    assert.deepEqual(h.calls.fetchUrls, []);
    assert.deepEqual(h.calls.nativeFetchUrls, []);
    assert.equal(h.calls.download + h.calls.install + h.calls.relaunch, 0);
    assert.equal(h.updater.useUpdate().status, "idle");
    assert.equal(h.localStorage.getItem("harbor.update.pending"), pending);
  }
});

test("account requests use native-aware transport and retry with the refreshed token", async () => {
  let token = "old-test-token";
  const calls: unknown[] = [];
  const controller = new AbortController();
  const mocks = {
    "@/lib/theme-auth": {
      authToken: () => token,
      captureSessionScope: () => () => true,
      refreshToken: async () => {
        token = "new-test-token";
        return true;
      },
    },
    "@/lib/config/endpoints": { HARBOR_API_BASE: "https://example.test" },
    "@/lib/safe-fetch": {
      safeFetch: async (url: string, options: { headers: unknown; signal: unknown }) => {
        calls.push({
          url,
          ...options,
          headers: Object.fromEntries(new Headers(options.headers as HeadersInit)),
        });
        return {
          status: calls.length === 1 ? 401 : 200,
          ok: calls.length > 1,
          json: async () => ({ user: { badges: [{ name: "tester" }] } }),
        };
      },
    },
  };
  const client = load<typeof import("../src/lib/account/client")>(
    "src/lib/account/client.ts",
    {
      ...mocks,
      "./authenticated-fetch": load("src/lib/account/authenticated-fetch.ts", mocks, {}),
    },
    {},
  );
  await client.getJson("/identity/api/me", { bearer: true, signal: controller.signal });
  assert.deepEqual(
    calls,
    ["old-test-token", "new-test-token"].map((value) => ({
      url: "https://example.test/themes/api/identity/api/me",
      headers: { authorization: `Bearer ${value}` },
      signal: controller.signal,
    })),
  );
});

test("isolated context review never starts update requests", async () => {
  const h = harness({ contextReview: true });
  h.updater.startUpdateWatcher();
  await h.updater.checkForUpdate(true);
  assert.deepEqual(h.calls.headers, []);
  assert.deepEqual(h.calls.fetchUrls, []);
  assert.deepEqual(h.calls.nativeFetchUrls, []);
  assert.equal(h.calls.download, 0);
  assert.equal(h.calls.install, 0);
});

test("normal channels discover GitHub releases without the old manifest headers", async () => {
  for (const beta of [false, true]) {
    const h = harness({ beta });
    await h.updater.checkForUpdate();
    assert.deepEqual(h.calls.headers, []);
    assert.equal(h.updater.useUpdate().version, "0.9.123");
    assert.equal(h.updater.useUpdate().panelOpen, true);
  }
});

test("development simulation shows the real prompt and cannot install", async () => {
  const h = harness({ dev: true });
  await h.updater.simulateUpdate();
  assert.equal(h.updater.useUpdate().version, "1.0.2");
  assert.equal(h.updater.useUpdate().panelOpen, true);
  await h.updater.downloadUpdate();
  await h.updater.installUpdate();
  await h.updater.openManualDownload();
  assert.equal(h.calls.download + h.calls.install + h.calls.manual, 0);
  const production = harness();
  await production.updater.simulateUpdate();
  assert.equal(production.updater.useUpdate().status, "idle");
});

test("beta users are offered a stable release that is ahead of beta", async () => {
  const h = harness({ beta: true, versions: { beta: "1.0.5", stable: "1.1.0" } });
  await h.updater.checkForUpdate(true);
  const update = h.updater.useUpdate();
  assert.equal(update.status, "available");
  assert.equal(update.version, "1.1.0");
  assert.equal(update.channel, "stable");
});

test("beta users keep the newer beta when beta leads stable", async () => {
  const h = harness({ beta: true, versions: { beta: "1.1.0", stable: "1.0.5" } });
  await h.updater.checkForUpdate(true);
  const update = h.updater.useUpdate();
  assert.equal(update.status, "available");
  assert.equal(update.version, "1.1.0");
  assert.equal(update.channel, "beta");
});

test("GitHub discovery offers beta when no stable release exists and handles an empty list", async () => {
  const keepsBeta = harness({
    beta: true,
    versions: { beta: "1.1.0", stable: null },
    stableFailure: true,
  });
  await keepsBeta.updater.checkForUpdate(true);
  assert.equal(keepsBeta.updater.useUpdate().version, "1.1.0");
  assert.equal(keepsBeta.updater.useUpdate().channel, "beta");

  const quiet = harness({ beta: true, versions: { beta: null, stable: null } });
  await quiet.updater.checkForUpdate(true);
  assert.equal(quiet.updater.useUpdate().status, "uptodate");
});

test("the channel preference is durable and fails closed on storage failure", () => {
  const h = harness({ beta: true });
  assert.equal(h.channel.selectedUpdateChannel(), "beta");
  assert.ok(h.updater.setUpdateChannel("stable"));
  h.localStorage.setItem("harbor.settings", '{"betaUpdates":true}');
  assert.equal(h.channel.selectedUpdateChannel(), "stable");
  h.config.writable = false;
  assert.equal(h.updater.setUpdateChannel("beta"), false);
  assert.equal(h.channel.selectedUpdateChannel(), "stable");
  for (const value of [
    "not-json",
    "{}",
    '{"channel":"preview","normal":"beta"}',
    '{"channel":"stable","normal":"beta"}',
  ]) {
    assert.equal(h.channel.parseChannelPreference(value), null);
  }
});

test("a stored experimental preference reads as the normal channel it kept", async () => {
  for (const normal of ["stable", "beta"] as const) {
    const h = harness({ versions: { stable: "1.0.0", beta: "1.0.1" }, version: "0.9.999" });
    h.localStorage.setItem(
      h.channel.UPDATE_CHANNEL_KEY,
      JSON.stringify({ channel: "experimental", normal }),
    );
    assert.equal(h.channel.selectedUpdateChannel(), normal);
    await h.updater.checkForUpdate(true);
    assert.equal(h.updater.useUpdate().status, "available");
    assert.equal(h.updater.useUpdate().channel, normal);
  }
});

test("explicit stable choice never invokes the legacy inferred-beta fallback", async () => {
  const h = harness();
  h.updater.setUpdateChannel("stable");
  h.config.nativeMissing = true;
  await h.updater.checkForUpdate();
  assert.deepEqual(h.calls.headers, []);
  assert.equal(h.calls.fetchHeaders.length, 0);
});

test("GitHub discovery does not use legacy prerelease inference", async () => {
  const h = harness();
  h.config.nativeMissing = true;
  h.config.raw = { version: "0.9.20" };
  await h.updater.checkForUpdate();
  assert.deepEqual(h.calls.headers, []);
});

test("a change of edition downloads, installs and reopens, and leaves no update behind", async () => {
  const h = mac();
  h.localStorage.setItem("harbor.update.pending", '{"version":"1.0.1"}');
  let release!: () => void;
  h.config.downloadWait = new Promise((resolve) => (release = resolve));
  const switching = h.edition.switchToSwift();
  assert.equal(h.edition.editionSwitchState().status, "checking");
  await new Promise((resolve) => setImmediate(resolve));
  assert.deepEqual(h.calls.headers, [{ timeout: 15_000, edition: "swift" }]);
  assert.deepEqual(h.edition.editionSwitchState(), {
    status: "downloading",
    downloadedBytes: 50,
    totalBytes: 200,
  });
  assert.equal(h.localStorage.getItem("harbor.update.pending"), '{"version":"1.0.1"}');
  release();
  await switching;
  assert.equal(h.edition.editionSwitchState().status, "installing");
  assert.equal(h.calls.install, 1);
  assert.equal(h.calls.relaunch, 1);
  assert.equal(h.localStorage.getItem("harbor.update.pending"), null);
  assert.equal(h.updater.useUpdate().status, "idle");
});

test("a change of edition that fails says why, and can be tried again", async () => {
  const failures: Array<[string, Partial<ReturnType<typeof harness>["config"]>]> = [
    ["feed", { nativeFailures: 1 }],
    ["older", { noArchive: true }],
    ["signature", { signatureFailure: true }],
    ["install", { installFailure: true }],
  ];
  for (const [reason, broken] of failures) {
    const h = mac();
    Object.assign(h.config, broken);
    await h.edition.switchToSwift();
    assert.deepEqual(h.edition.editionSwitchState(), { status: "failed", reason });
    assert.equal(h.calls.relaunch, 0, reason);
    assert.equal(h.localStorage.getItem("harbor.update.pending"), null, reason);
    Object.assign(h.config, {
      nativeFailures: 0,
      noArchive: false,
      signatureFailure: false,
      installFailure: false,
    });
    await h.edition.switchToSwift();
    assert.equal(h.calls.relaunch, 1, reason);
  }
});

test("an edition that is in place but did not open is only opened by the next try", async () => {
  const h = mac();
  h.config.relaunchFailure = true;
  await h.edition.switchToSwift();
  assert.deepEqual(h.edition.editionSwitchState(), { status: "failed", reason: "reopen" });
  h.config.relaunchFailure = false;
  await h.edition.switchToSwift();
  assert.deepEqual([h.calls.download, h.calls.install, h.calls.relaunch], [1, 1, 1]);
});

test("an update and a change of edition never run at the same time", async () => {
  const wait = () => {
    let release!: () => void;
    const until = new Promise<void>((resolve) => (release = resolve));
    return { until, release };
  };
  const tick = () => new Promise((resolve) => setImmediate(resolve));

  const updating = mac();
  await updating.updater.checkForUpdate();
  const first = wait();
  updating.config.downloadWait = first.until;
  const update = updating.updater.downloadUpdate();
  await tick();
  assert.equal(updating.updater.useUpdate().status, "downloading");
  await updating.edition.switchToSwift();
  assert.equal(updating.edition.editionSwitchState().status, "idle");
  assert.equal(updating.calls.download, 1);
  first.release();
  await update;

  const changing = mac();
  await changing.updater.checkForUpdate();
  const second = wait();
  changing.config.downloadWait = second.until;
  // Asked for in the same moment, only one of the two goes ahead.
  const late = changing.updater.downloadUpdate();
  const change = changing.edition.switchToSwift();
  await tick();
  await late;
  await changing.updater.checkForUpdate(true);
  await changing.updater.downloadUpdate();
  assert.equal(changing.updater.useUpdate().status, "available");
  assert.equal(changing.edition.editionSwitchState().status, "downloading");
  assert.equal(changing.calls.download, 1);
  second.release();
  await change;

  const staged = mac();
  await staged.updater.checkForUpdate();
  await staged.updater.downloadUpdate();
  const third = wait();
  staged.config.downloadWait = third.until;
  const over = staged.edition.switchToSwift();
  await staged.updater.installUpdate();
  assert.equal(staged.updater.useUpdate().status, "downloaded");
  assert.equal(staged.localStorage.getItem("harbor.update.pending"), null);
  third.release();
  await over;
  assert.equal(staged.calls.install, 1);
});

test("only the Mac app changes edition", async () => {
  const h = harness();
  h.localStorage.setItem("harbor.onboarding", "onboarded");
  await h.edition.switchToSwift();
  assert.equal(h.edition.editionSwitchState().status, "idle");
  assert.deepEqual(h.calls.headers, []);
  assert.equal(h.opened().editionNoticeDue(), false);
  assert.equal(h.localStorage.getItem("harbor.update.edition-card"), null);
});

test("the edition card is due once, after an update and never on a first launch", () => {
  const KEY = "harbor.update.edition-card";
  const fresh = mac();
  assert.equal(fresh.notice.editionNoticeDue(), false);
  // Setting up finished, and the page was loaded again in the same version.
  fresh.localStorage.setItem("harbor.onboarding", "onboarded");
  assert.equal(fresh.opened().editionNoticeDue(), false);
  assert.equal(fresh.opened("1.0.2").editionNoticeDue(), true);

  const existing = mac();
  existing.localStorage.removeItem(KEY);
  existing.localStorage.setItem("harbor.onboarding", "onboarded");
  assert.equal(existing.opened().editionNoticeDue(), true);
  // Not answered: it comes back.
  const again = existing.opened();
  assert.equal(again.editionNoticeDue(), true);
  again.settleEditionNotice();
  assert.equal(again.editionNoticeDue(), false);
  assert.equal(existing.opened().editionNoticeDue(), false);
  assert.equal(existing.opened("2.0.0").editionNoticeDue(), false);
});

test("background checks keep a downloaded Mac update ready until install", async () => {
  const h = mac();
  await h.updater.checkForUpdate();
  await h.updater.downloadUpdate();
  await h.updater.checkForUpdate();
  assert.equal(h.updater.useUpdate().status, "downloaded");
  assert.equal(h.calls.headers.length, 1);
  await h.updater.installUpdate();
  assert.equal(h.calls.install, 1);
  assert.equal(h.calls.relaunch, 1);
});

test("manual downloads open GitHub without guessing another platform's asset", async () => {
  for (const platform of ["darwin-x86_64", "darwin-aarch64", "linux-x86_64"]) {
    const h = harness({ platform });
    await h.updater.openManualDownload();
    assert.deepEqual(h.calls.manualUrls, ["https://github.com/Xhadou/Harbor/releases"]);
    assert.equal(h.calls.download + h.calls.install, 0);
  }
});

test("a Mac release without an in-app archive opens its exact disk image", async () => {
  const h = mac();
  h.config.noArchive = true;
  await h.updater.checkForUpdate();
  await h.updater.downloadUpdate();
  assert.deepEqual(h.calls.manualUrls, [
    "https://github.com/Xhadou/Harbor/releases/download/v0.9.123/Harbor_0.9.123_aarch64.dmg",
  ]);
});

test("channel changes are blocked during a download; external changes invalidate its completion", async () => {
  const h = mac();
  await h.updater.checkForUpdate();
  const wait = deferred<void>();
  h.config.downloadWait = wait.promise;
  const download = h.updater.downloadUpdate();
  while (h.calls.download === 0) await Promise.resolve();
  assert.equal(h.updater.setUpdateChannel("beta"), false);
  assert.equal(h.channel.selectedUpdateChannel(), "stable");
  h.channel.writeUpdateChannel("beta");
  wait.resolve();
  await download;
  await h.updater.installUpdate();
  assert.equal(h.updater.useUpdate().status, "idle");
  assert.equal(h.calls.install, 0);
});

test("switching after download or during native preparation prevents stale installation", async () => {
  const h = mac();
  await h.updater.checkForUpdate();
  await h.updater.downloadUpdate();
  h.config.installPreparation = () => {
    h.channel.writeUpdateChannel("beta");
  };
  await h.updater.installUpdate();
  assert.equal(h.calls.install, 0);
  assert.equal(h.updater.useUpdate().status, "idle");
  assert.equal(h.localStorage.getItem("harbor.update.pending"), null);
  h.config.installPreparation = null;
  await h.updater.checkForUpdate();
  await h.updater.downloadUpdate();
  assert.ok(h.updater.setUpdateChannel("stable"));
  await h.updater.installUpdate();
  assert.equal(h.calls.install, 0);
});

test("backups neither enroll another device nor erase this device's channel or staged state", async () => {
  const h = harness();
  h.updater.setUpdateChannel("beta");
  h.localStorage.setItem("harbor.update.pending", "local-pending");
  const empty = {};
  const backup = load<BackupModule>(
    "src/lib/backup.ts",
    {
      "@/lib/download-text": empty,
      "@/lib/settings/file-store": { writeSettingsFile: async () => {} },
      "@/lib/profile-sync/backup-payload": { buildSyncBackup: () => ({}) },
      "@/lib/account/device-owner": { PARKED_SECRETS_PREFIX: "harbor.parked-secrets.v1." },
      "@/lib/backup-seal": { isSealedEntries: () => false },
      "@/lib/profiles": { readAllProfilesIdentity: () => [] },
      "@/lib/active-profile-id": { activeProfileId: () => "local" },
      "@/lib/secret-store": {
        getAllSecrets: () => ({}),
        isSecretKey: () => false,
        flushSecrets: async () => {},
      },
      "@/lib/storage-recovery": h.recovery,
      "@/lib/layout-sync/restored-settings": {
        keepSettingsProgress() {},
        noteSettingsRestored() {},
      },
      "@/lib/removed-feature-keys": {
        isRemovedFeatureKey: () => false,
        REMOVED_FEATURES_PURGED_KEY: "harbor.removed-features.purged.v1",
      },
      "@/lib/local-library": {
        localLibraryReady: async () => {},
        readLocalLibrary: () => ({}),
        restoreLocalLibrary() {},
      },
    },
    { localStorage: h.localStorage },
  );
  const exported = await backup.buildBackup();
  assert.ok(!Object.keys(exported.data).some((key) => key.startsWith("harbor.update.")));
  const imported = {
    ...exported,
    sections: undefined,
    data: {
      "harbor.example": "value",
      "harbor.update.pending": "foreign-pending",
      [h.channel.UPDATE_CHANNEL_KEY]: '{"channel":"stable","normal":"stable"}',
    },
  };
  const parsed = backup.parseBackup(JSON.stringify(imported));
  assert.ok(parsed.ok);
  if (parsed.ok) assert.deepEqual(parsed.backup.data, { "harbor.example": "value" });
  await backup.applyBackup(imported);
  assert.equal(h.channel.selectedUpdateChannel(), "beta");
  assert.equal(h.localStorage.getItem("harbor.update.pending"), "local-pending");
});

test("GitHub discovery compares numeric versions and ignores drafts, utilities and older releases", () => {
  const { selectGithubUpdate } = harness().githubUpdate;
  const releases = [
    { tag_name: "v1.0.9", published_at: "2099-01-01" },
    { tag_name: "v1.0.10-beta", prerelease: true },
    { tag_name: "v9.0.0", draft: true },
    { tag_name: "libmpv-999" },
    { tag_name: "v1.0.1" },
  ];
  assert.equal(selectGithubUpdate(releases, "1.0.1", "beta")?.version, "1.0.10");
  assert.equal(selectGithubUpdate(releases, "1.0.10"), null);
  assert.equal(selectGithubUpdate([], "1.0.1"), null);
});

test("failed GitHub checks report an error instead of claiming up to date", async () => {
  const h = harness();
  h.config.status = 403;
  await h.updater.checkForUpdate(true);
  assert.equal(h.updater.useUpdate().status, "error");
});

test("GitHub discovery skips releases without usable assets", async () => {
  const base = "https://github.com/Xhadou/Harbor/releases/download/";
  const asset = (tag: string, name: string) => ({
    name,
    browser_download_url: `${base}${tag}/${name}`,
    size: 1,
  });
  const release = (tag: string, assets: unknown[]) => ({ tag_name: tag, assets });
  let releases = [
    release("v1.0.3", []),
    release("v1.0.2", [asset("v1.0.2", "Harbor_1.0.2_aarch64.dmg")]),
  ];
  const github = load<typeof import("../src/lib/updater/github-update")>(
    "src/lib/updater/github-update.ts",
    {
      "@/lib/safe-fetch": {
        safeFetch: async () => ({ ok: true, json: async () => releases }),
      },
      "./github-release-format": githubFormat,
    },
    {},
  );
  const update = await github.discoverGithubUpdate("1.0.0", "darwin-aarch64", "stable");
  assert.equal(update?.version, "1.0.2");
  assert.equal(update?.url, asset("v1.0.2", "Harbor_1.0.2_aarch64.dmg").browser_download_url);
  releases = [release("v1.0.3", [asset("v1.0.3", "notes.txt")])];
  assert.equal(await github.discoverGithubUpdate("1.0.0", "darwin-aarch64", "stable"), null);
});

test("releases count under the project's old and new name, and under no other", () => {
  const { releaseIsComplete } = harness().githubUpdate;
  const from = (address: string, name: string) =>
    releaseIsComplete({ assets: [{ name, browser_download_url: `${address}/v1.0.2/${name}` }] });
  // After the rename GitHub answers the old address too, but names only the new one in its answer.
  for (const project of ["Harbor", "Loaf"]) {
    const downloads = `https://github.com/Xhadou/${project}/releases/download`;
    assert.ok(from(downloads, "harbor-v1.0.2-windows-x64.exe"), project);
    assert.ok(from(downloads, "loaf-v1.0.2-windows-x64.exe"), project);
    assert.ok(!from(downloads, "other-v1.0.2-windows-x64.exe"), project);
  }
  for (const elsewhere of [
    "https://github.com/Xhadou/Loafer/releases/download",
    "https://github.com/someone/Loaf/releases/download",
    "https://example.test/https://github.com/Xhadou/Loaf/releases/download",
  ])
    assert.ok(!from(elsewhere, "loaf-v1.0.2-windows-x64.exe"), elsewhere);
});

test("channel-prefixed macOS artifacts keep architecture detection", () => {
  const { githubUpdate } = harness();
  const base = "https://github.com/Xhadou/Harbor/releases/download/v1.2.3-beta/";
  const names = [
    "Harbor_1.2.3_beta_macos-apple-silicon-aarch64.dmg",
    "Harbor_1.2.3_beta_macos-intel-x64.dmg",
  ];
  const assets = names.map((name) => ({
    name,
    browser_download_url: `${base}${name}`,
  }));

  assert.equal(githubUpdate.githubDownloadAsset({ assets }, "darwin-aarch64")?.name, names[0]);
  assert.equal(githubUpdate.githubDownloadAsset({ assets }, "darwin-x86_64")?.name, names[1]);
});

test("GitHub downloads match the Mac's architecture, independent of asset order", () => {
  const { githubDownloadAsset } = harness().githubUpdate;
  const names = [
    "Harbor_1.0.2_x64.dmg",
    "Harbor_1.0.2_arm64.exe",
    "Harbor_1.0.2_aarch64.dmg",
    "Harbor_1.0.2_x64-setup.exe",
    "harbor-shipyard-v1.0.2.exe",
  ];
  const raw = {
    assets: names.map((name) => ({
      name,
      browser_download_url: `https://github.com/Xhadou/Harbor/releases/download/v1.0.2/${name}`,
    })),
  };
  for (const assets of [raw.assets, [...raw.assets].reverse()]) {
    assert.equal(githubDownloadAsset({ assets }, "linux-x86_64"), null);
    assert.equal(githubDownloadAsset({ assets }, "darwin-aarch64")?.name, names[2]);
    assert.equal(githubDownloadAsset({ assets }, "darwin-x86_64")?.name, names[0]);
    assert.equal(githubDownloadAsset({ assets }, undefined), null);
  }
  const armOnly = { assets: [raw.assets[2]] };
  assert.equal(githubDownloadAsset(armOnly, "darwin-x86_64"), null);
  assert.equal(
    githubDownloadAsset(
      {
        assets: [
          { name: "Harbor_1.0.2_x64.dmg", browser_download_url: "https://example.test/fake.dmg" },
        ],
      },
      "darwin-x86_64",
    ),
    null,
  );
});

test("stable preferences exclude newer beta releases while beta preferences include both channels", async () => {
  for (const beta of [false, true]) {
    const h = harness({ beta, version: "0.9.999", versions: { stable: "1.0.0", beta: "1.0.1" } });
    await h.updater.checkForUpdate(true);
    assert.equal(h.updater.useUpdate().version, beta ? "1.0.1" : "1.0.0");
    assert.equal(h.updater.useUpdate().channel, beta ? "beta" : "stable");
  }
  const h = harness({ version: "1.0.0", versions: { stable: "1.0.0", beta: "1.0.1" } });
  await h.updater.checkForUpdate(true);
  assert.equal(h.updater.useUpdate().status, "uptodate");
  const { selectGithubUpdate } = h.githubUpdate;
  assert.equal(
    selectGithubUpdate([{ tag_name: "v1.0.2", prerelease: true }], "1.0.0", "stable"),
    null,
  );
  assert.equal(
    selectGithubUpdate([{ tag_name: "v1.0.2-beta", prerelease: false }], "1.0.0", "stable"),
    null,
  );
  const simulation = harness({ dev: true });
  await simulation.updater.simulateUpdate("beta");
  assert.equal(simulation.updater.useUpdate().channel, "beta");
  assert.equal(simulation.updater.useUpdate().status, "available");
});

test("Mac download is not cut off by the update check's short timeout", async () => {
  const h = mac();
  await h.updater.checkForUpdate(true);
  await h.updater.downloadUpdate();
  assert.equal(h.updater.useUpdate().status, "downloaded");
  const { timeout } = h.config.downloadOptions as { timeout: number };
  assert.ok(timeout >= 30 * 60_000);
});

test("Mac asks the updater again on Download when its first answer failed", async () => {
  const h = mac();
  h.config.nativeFailures = 1;
  await h.updater.checkForUpdate(true);
  await h.updater.downloadUpdate();
  assert.equal(h.updater.useUpdate().status, "downloaded");
  assert.equal(h.calls.download, 1);
  assert.equal(h.calls.manual, 0);
});

test("Mac shows an error, not the browser, while the updater keeps failing", async () => {
  const h = mac();
  h.config.nativeFailures = 2;
  await h.updater.checkForUpdate(true);
  await h.updater.downloadUpdate();
  assert.equal(h.updater.useUpdate().status, "error");
  assert.match(h.updater.useUpdate().error ?? "", /error sending request/);
  assert.equal(h.calls.manual, 0);
});

test("Mac still links to a release that has no in-app archive", async () => {
  const h = mac();
  h.config.noArchive = true;
  await h.updater.checkForUpdate(true);
  await h.updater.downloadUpdate();
  assert.equal(h.updater.useUpdate().status, "available");
  assert.equal(h.calls.manual, 1);
});

test("Mac says how large the in-app download is", async () => {
  const h = mac();
  await h.updater.checkForUpdate(true);
  assert.equal(h.updater.useUpdate().size, 7);
});

test("Retry after a failed download checks again and downloads without a second press", async () => {
  const h = mac();
  h.config.signatureFailure = true;
  await h.updater.checkForUpdate(true);
  await h.updater.downloadUpdate();
  assert.equal(h.updater.useUpdate().status, "error");
  assert.equal(h.updater.useUpdate().errorStep, "download");
  h.config.signatureFailure = false;
  await h.updater.retryUpdate();
  assert.equal(h.updater.useUpdate().status, "downloaded");
  assert.equal(h.updater.useUpdate().retrying, false);
  assert.equal(h.calls.download, 2);
});

test("after the restart Loaf says what it updated to, once", async () => {
  const h = mac();
  h.localStorage.setItem(
    "harbor.update.pending",
    JSON.stringify({ version: "0.9.121", from: "0.9.120", notes: "- Fixed" }),
  );
  h.updater.startUpdateWatcher();
  for (let i = 0; i < 20; i++) await new Promise((r) => setTimeout(r, 0));
  assert.deepEqual(h.updater.useUpdate().justUpdated, {
    version: "0.9.121",
    from: "0.9.120",
    notes: "- Fixed",
  });
  assert.equal(h.localStorage.getItem("harbor.update.pending"), null);
  h.updater.dismissJustUpdated();
  assert.equal(h.updater.useUpdate().justUpdated, null);
});

test("a check that fails again on Retry keeps its card up", async () => {
  const h = mac();
  h.config.status = 403;
  await h.updater.checkForUpdate(true);
  await h.updater.retryUpdate();
  assert.equal(h.updater.useUpdate().status, "error");
  assert.equal(h.updater.useUpdate().panelOpen, true);
  assert.equal(h.calls.download, 0);
});
