import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

const read = (path) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

// Execute production functions with isolated storage and no network or React rendering.
function load(path, mocks = {}, storage = undefined) {
  const defaultMocks = {
    "@/lib/cw-profile": { separateLibraryScope: () => null },
    "@/lib/profile-library": {
      libraryHeldByOthers: () => false,
      ownLibraryRecord: () => null,
      ownsLibraryItem: () => true,
      recordLibraryOwnership: () => {},
      setLibraryCloudProbe: () => {},
      subscribeLibOwners: () => () => {},
    },
    "@/lib/watchlist-cloud-id": { knownImdbId: () => null },
    "@/lib/nuvio/nuvio-sync": {
      isNuvioProviderActive: () => false,
      resolveNuvioProfileIndex: () => 1,
    },
    "@/lib/nuvio/nuvio-library": {
      readCachedNuvioLibrary: () => [],
      pullNuvioLibraryDelta: async () => [],
      setCachedNuvioLibraryIfChanged: () => false,
    },
    "@/lib/nuvio/nuvio-client": {
      isNuvioSignedIn: () => false,
      loadNuvioState: () => ({ session: null, profiles: [], activeProfileIndex: 1 }),
    },
  };
  const merged = { ...defaultMocks, ...mocks };
  const output = ts.transpileModule(read(path), {
    compilerOptions: {
      target: ts.ScriptTarget.ES2022,
      module: ts.ModuleKind.CommonJS,
      jsx: ts.JsxEmit.ReactJSX,
    },
  }).outputText;
  const exports = {};
  new Function("require", "exports", "localStorage", output)(
    (name) => merged[name] ?? {},
    exports,
    storage,
  );
  return exports;
}

const tab = load("src/views/library/watchlist-tab.tsx", {
  "@/lib/trakt/to-meta": load("src/lib/trakt/to-meta.ts"),
  "@/lib/stremio": { libraryMetaType: (type) => type },
  "./shared": { parseTs: (value) => (value ? Date.parse(value) : null) },
});
const local = (id, imdbId) => ({ id, imdbId, type: "movie", name: "Aladdin", addedAt: 1 });
const cloud = (id) => ({ _id: id, type: "movie", name: "Aladdin", removed: false });
const trakt = (tmdb, imdb, year) => ({
  type: "movie",
  title: "Aladdin",
  year,
  ids: { tmdb, imdb },
});

test("card watchlist checks reuse parsed entries and observe writes and profile switches", () => {
  const values = new Map([
    [
      "harbor.profiles.v1",
      JSON.stringify({ activeId: "one", profiles: [{ id: "one" }, { id: "two" }] }),
    ],
    ["harbor.watchlist.v1.one", JSON.stringify([local("tt1")])],
    ["harbor.watchlist.v1.two", JSON.stringify([local("tt2")])],
  ]);
  const storage = {
    getItem: (key) => values.get(key) ?? null,
    setItem: (key, value) => values.set(key, value),
    removeItem: (key) => values.delete(key),
  };
  const watchlist = load(
    "src/lib/watchlist.ts",
    {
      "@/lib/storage-recovery": {
        setItemWithRecovery: (key, value) => {
          storage.setItem(key, value);
          return true;
        },
      },
      "@/lib/cinemeta": { persistableAddonOrigin: (v) => v, persistableVideos: (v) => v },
    },
    storage,
  );
  const originalParse = JSON.parse;
  let entryParses = 0;
  JSON.parse = (raw, ...args) => {
    if (raw === values.get("harbor.watchlist.v1.one")) entryParses++;
    return originalParse(raw, ...args);
  };
  try {
    for (let i = 0; i < 200; i++) assert.equal(watchlist.watchlistHas("tt1"), true);
    assert.equal(entryParses, 1);
  } finally {
    JSON.parse = originalParse;
  }
  watchlist.addToWatchlist({ id: "tt3", name: "Added", type: "movie" });
  assert.equal(watchlist.watchlistHas("tt3"), true);
  assert.equal(watchlist.watchlistHas("tt1"), true);
  values.set("harbor.watchlist.v1.one", "[]");
  assert.equal(watchlist.watchlistHas("tt1"), false);
  values.set("harbor.profiles.v1", JSON.stringify({ activeId: "two", profiles: [{ id: "two" }] }));
  assert.equal(watchlist.watchlistHas("tt2"), true);
  assert.equal(watchlist.watchlistHas("tt3"), false);
});

test("same-name remakes with different years remain separate", () => {
  const result = tab.mergeWatchlist([], [], [trakt(1, "tt1", 1992), trakt(2, "tt2", 2019)]);
  assert.equal(result.length, 2);
});

test("unknown-year local and Stremio titles are not collapsed by name", () => {
  const result = tab.mergeWatchlist([local("tmdb:movie:2")], [cloud("tt1")], []);
  assert.equal(result.length, 2);
});

test("IMDb aliases combine local, Stremio and Trakt while preserving removal handles", () => {
  const result = tab.mergeWatchlist(
    [local("tmdb:movie:1", "tt1")],
    [cloud("tt1")],
    [trakt(1, "tt1", 1992)],
  );
  assert.equal(result.length, 1);
  assert.equal(result[0].stremioId, "tt1");
  assert.equal(result[0].localId, "tmdb:movie:1");
});

test("bookmarked-only filtering excludes temporary entries in both library modes", () => {
  for (const mode of ["library", "watchlist"]) {
    const items = [
      cloud("tt1"),
      { ...cloud("tt2"), temp: true },
      { ...cloud("tt3"), removed: true },
    ];
    assert.deepEqual(
      tab.filterLibrary(items, true, mode).map((item) => item._id),
      ["tt1"],
    );
  }
});

test("a late identity bridge collapses both pre-existing ID forms", () => {
  const result = tab.mergeWatchlist(
    [local("tmdb:movie:1", "tt1")],
    [cloud("tt1"), cloud("tmdb:movie:1")],
    [trakt(1, "tt1", 1992)],
  );
  assert.equal(result.length, 1);
  assert.equal(result[0].localId, "tmdb:movie:1");
});

function watchlist(mocks = {}) {
  const data = new Map();
  const storage = {
    getItem: (key) => data.get(key) ?? null,
    setItem: (key, value) => data.set(key, value),
    removeItem: (key) => data.delete(key),
  };
  const api = load(
    "src/lib/watchlist.ts",
    {
      "@/lib/storage-recovery": {
        setItemWithRecovery: (key, value) => {
          data.set(key, value);
          return true;
        },
      },
      "@/lib/cinemeta": {
        persistableAddonOrigin: () => undefined,
        persistableVideos: () => undefined,
      },
      "@/lib/auth": { readActiveStremioAuthKey: () => null },
      "@/lib/trakt/ids": { stremioIdToTraktTarget: () => ({ ok: false }) },
      "@/lib/simkl/session": { isAuthenticated: () => false },
      ...mocks,
    },
    storage,
  );
  return api;
}

test("unchanged aggregate responses stop the subscriber refresh cycle", () => {
  const api = watchlist();
  let notifications = 0;
  api.subscribeWatchlist(() => {
    notifications++;
    assert.ok(notifications <= 1, "unchanged response must not recursively notify");
    api.setWatchlistAggregate(["tt2", "tt1", "tt1"]);
  });
  api.setWatchlistAggregate(["tt1", "tt2"]);
  assert.equal(notifications, 1);
});

test("removing a known film also removes its local IMDb/TMDB twin", () => {
  const api = watchlist();
  api.addToWatchlist(local("tmdb:movie:1", "tt1"));
  api.addToWatchlist(local("tt1"));
  api.setWatchlistAggregate(["tt1", "tmdb:movie:1", "tt2"]);
  assert.equal(api.toggleWatchlist({ ...local("tmdb:movie:1", "tt1") }), false);
  assert.deepEqual(api.readLocalEntries(), []);
  assert.deepEqual(api.watchlistAllIds(), ["tt2"]);
});

test("all library groupings retain virtualization and local removal wiring", () => {
  const source = read("src/views/library/watchlist-tab.tsx");
  const grids = source.match(/<GroupedGrid\b[\s\S]*?\/>/g);
  assert.equal(grids.length, 1);
  for (const grid of grids) {
    assert.match(grid, /onRemoveLocal=\{handleRemoveLocal\}/);
    assert.match(grid, /scrollRef=\{scrollRef\}/);
  }
  const shared = read("src/views/library/shared.tsx");
  assert.equal((shared.match(/localId=\{it.localId\}/g) ?? []).length, 2);
  assert.match(shared, /else if \(onRemoveLocal && localId\) onRemoveLocal\(localId\)/);
});

test("anime search fallback retains animation, full-name and exact-year guards", () => {
  const source = read("src/views/detail.tsx");
  assert.match(source, /if \(animeLike && name && name.trim\(\).length >= 2\)/);
  assert.match(source, /hits.filter\(\(h\) => norm\(h.name\) === target\)/);
  assert.match(source, /candidates.find\(\(h\) => parseInt\(h.year \?\? "", 10\) === yr\)/);
});

test("invalidated refreshes cannot publish or retain stale membership", async () => {
  const published = [];
  let finishTrakt;
  let current = true;
  const api = load("src/lib/watchlist-sync.tsx", {
    "@/lib/stremio": { library: async () => [cloud("tt1")] },
    "@/lib/trakt/watchlist": {
      fetchWatchlist: () =>
        new Promise((resolve) => {
          finishTrakt = resolve;
        }),
    },
    "@/lib/watchlist": {
      setWatchlistAggregate: (ids) => published.push(ids),
      setWatchlistCloudIds: () => {},
      settleWithCloud: () => {},
    },
  });
  const pending = api.refreshWatchlistAggregates("test-auth", true, false, () => current);
  await Promise.resolve();
  current = false;
  finishTrakt([trakt(1, "tt1", 1992)]);
  await pending;
  assert.deepEqual(published, []);
  api.setStremioAggregate(["tt2"]);
  assert.deepEqual(published, [["tt2"]]);
});

test("current refreshes combine all connected providers and exclude temporary items", async () => {
  const published = [];
  const api = load("src/lib/watchlist-sync.tsx", {
    "@/lib/stremio": { library: async () => [cloud("tt1"), { ...cloud("tt9"), temp: true }] },
    "@/lib/trakt/watchlist": { fetchWatchlist: async () => [trakt(2, "tt2", 1992)] },
    "@/lib/simkl/watchlist": { fetchWatchlist: async () => [trakt(3, "tt3", 2019)] },
    "@/lib/watchlist": {
      setWatchlistAggregate: (ids) => published.push(ids),
      setWatchlistCloudIds: () => {},
      settleWithCloud: () => {},
    },
  });
  const items = await api.refreshWatchlistAggregates("test-auth", true, true);
  assert.equal(items.length, 1);
  assert.deepEqual(published, [["tt1", "tt2", "tmdb:movie:2", "tt3", "tmdb:movie:3"]]);
});

test("a late Nuvio snapshot cannot clear the next account's watchlist membership", async () => {
  const previousWindow = globalThis.window;
  const previousDocument = globalThis.document;
  const listeners = new Map();
  const cleanups = [];
  const published = [];
  let accountId = "user-a";
  let finishA;
  let finishB;
  const pullA = new Promise((resolve) => {
    finishA = resolve;
  });
  const pullB = new Promise((resolve) => {
    finishB = resolve;
  });

  globalThis.window = {
    addEventListener: (name, listener) => listeners.set(name, listener),
    removeEventListener: (name) => listeners.delete(name),
  };
  globalThis.document = {
    visibilityState: "visible",
    addEventListener: () => {},
    removeEventListener: () => {},
  };

  try {
    const api = load("src/lib/watchlist-sync.tsx", {
      react: {
        useEffect: (effect) => {
          cleanups.push(effect());
        },
      },
      "@/lib/auth": { useAuth: () => ({ authKey: null }) },
      "@/lib/settings": { useSettings: () => ({ settings: { accountProvider: "nuvio" } }) },
      "@/lib/trakt/provider": { useTrakt: () => ({ isConnected: false }) },
      "@/lib/simkl/provider": { useSimkl: () => ({ isConnected: false }) },
      "@/lib/nuvio/nuvio-sync": {
        isNuvioProviderActive: () => true,
        resolveNuvioProfileIndex: () => 1,
      },
      "@/lib/nuvio/nuvio-client": { getNuvioAccountId: () => accountId },
      "@/lib/nuvio/nuvio-library": {
        readCachedNuvioLibrary: () => [{ content_id: accountId === "user-a" ? "tt-a" : "tt-b" }],
        pullNuvioLibrarySnapshot: () => (accountId === "user-a" ? pullA : pullB),
      },
      "@/lib/watchlist": {
        setWatchlistAggregate: (ids) => published.push([...ids]),
        setWatchlistCloudIds: () => {},
        settleWithCloud: () => {},
      },
    });

    api.WatchlistSync();
    accountId = "user-b";
    listeners.get("harbor:nuvio-state-changed")();
    finishB([{ content_id: "tt-b" }]);
    await pullB;
    finishA([]);
    await pullA;
    await Promise.resolve();
    assert.deepEqual(published.at(-1), ["tt-b"]);
  } finally {
    for (const cleanup of cleanups) cleanup?.();
    globalThis.window = previousWindow;
    globalThis.document = previousDocument;
  }
});

// ------------------------------------------------ removed on another device

const LATER = "2099-01-01T00:00:00Z";
/** How Harbor's apps leave a removed title at Stremio: the same as one watched without saving it. */
const removedAt = (id, at = LATER) => ({ ...cloud(id), removed: true, temp: true, _mtime: at });
const here = (id) => ({ ...cloud(id), temp: false, _mtime: LATER });
const ids = (api) => api.readLocalEntries().map((e) => e.id);

test("a title another device removed from the Stremio library leaves this device's list", () => {
  const api = watchlist();
  api.addToWatchlist(local("tt1"));
  api.addToWatchlist(local("tmdb:movie:2", "tt2"));
  api.addToWatchlist(local("tt3"));
  api.settleWithCloud([here("tt1"), here("tt2"), here("tt3")]);
  assert.deepEqual(ids(api), ["tt1", "tmdb:movie:2", "tt3"]);
  let told = 0;
  api.subscribeWatchlist(() => told++);
  api.settleWithCloud([removedAt("tt1"), removedAt("tt2"), here("tt3")]);
  assert.deepEqual(ids(api), ["tt3"]);
  assert.equal(api.watchlistHas("tt1"), false);
  assert.equal(told, 1);
  api.settleWithCloud([removedAt("tt1"), removedAt("tt2"), here("tt3")]);
  assert.equal(told, 1, "an unchanged library tells nobody, or the list would ask for it again");
});

test("a title that never reached Stremio stays, also once it was watched", () => {
  const api = watchlist();
  api.addToWatchlist(local("tt1"));
  api.addToWatchlist(local("kitsu:5"));
  api.settleWithCloud([]);
  api.settleWithCloud([removedAt("tt1")]);
  assert.deepEqual(ids(api), ["tt1", "kitsu:5"]);
  // Stremio itself leaves no doubt.
  api.settleWithCloud([{ ...removedAt("tt1"), temp: false }]);
  assert.deepEqual(ids(api), ["kitsu:5"]);
});

test("a library that didn't come, or a title missing from it, removes nothing", () => {
  const api = watchlist();
  api.addToWatchlist(local("tt1"));
  api.settleWithCloud([here("tt1")]);
  api.settleWithCloud([]);
  assert.deepEqual(ids(api), ["tt1"]);
});

test("a title put back here after it was removed elsewhere stays", () => {
  const api = watchlist();
  api.addToWatchlist(local("tt1"));
  api.settleWithCloud([here("tt1")]);
  const old = removedAt("tt1", "2020-01-01T00:00:00Z");
  api.addToWatchlist(local("tt1"));
  api.settleWithCloud([old]);
  assert.deepEqual(ids(api), ["tt1"]);
});

test("a title counts as saved from the moment Stremio took it", async () => {
  let taken = true;
  const api = watchlist({
    "@/lib/auth": { readActiveStremioAuthKey: () => "test-auth" },
    "@/lib/watchlist-cloud-id": {
      knownImdbId: () => null,
      watchlistImdbId: async (id) => `tt${id.split(":")[2]}`,
    },
    "@/lib/stremio": {
      ANIME_CLOUD_ID: /^kitsu:/,
      cloudWriteId: (_id, imdb) => imdb,
      saveStremioBookmark: async () => taken,
    },
  });
  const add = async (id) => {
    api.toggleWatchlist({ id, type: "movie", name: "Aladdin" });
    await new Promise((done) => setTimeout(done, 0));
  };
  await add("tmdb:movie:1");
  taken = false;
  await add("tmdb:movie:2");
  api.settleWithCloud([removedAt("tt1"), removedAt("tt2")]);
  assert.deepEqual(ids(api), ["tmdb:movie:2"]);
});

test("with separate libraries a profile's own removal counts, though another still has it", () => {
  let record = null;
  let owns = true;
  let ownersChanged;
  const api = watchlist({
    "@/lib/profile-library": {
      ownLibraryRecord: () => record,
      ownsLibraryItem: () => owns,
      setLibraryCloudProbe: () => {},
      subscribeLibOwners: (fn) => (ownersChanged = fn),
    },
  });
  // Another profile's of the same name: this one's never got to Stremio.
  owns = false;
  api.addToWatchlist(local("tt1"));
  record = { on: false, t: Date.now() + 1000 };
  api.settleWithCloud([here("tt1")]);
  api.settleWithCloud([here("tt1")]);
  assert.deepEqual(ids(api), ["tt1"]);
  owns = true;
  record = { on: true, t: 1 };
  api.settleWithCloud([here("tt1")]);
  record = { on: false, t: Date.now() + 1000 };
  api.settleWithCloud([here("tt1")]);
  assert.deepEqual(ids(api), []);
  assert.equal(ownersChanged, undefined, "without a window nothing is subscribed");
});
