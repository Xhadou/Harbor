// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";
import * as keyed from "../src/lib/profile-sync/keyed-merge.ts";
import * as sharedLogin from "../src/lib/shared-login.ts";
import * as watchedByMerge from "../src/lib/profile-sync/watched-by-merge.ts";

type Carry = typeof import("../src/lib/layout-sync/signin-carry.ts");
type Library = typeof import("../src/lib/profile-library.ts");
type Item = { _id: string; removed?: boolean; temp?: boolean; name?: string; state?: object };
type Spec = {
  section: string;
  readPlain: (profileId: string, before?: unknown) => unknown;
  applyPlain: (profileId: string, payload: unknown) => void;
};
type Doc = Record<string, { items: Record<string, unknown>; gone: Record<string, number> }>;

/** Stremio as two devices see it: one library, one add-on collection, and a network. */
function stremio(items: Item[] = [], addons: string[] = []) {
  return {
    library: new Map(items.map((i) => [i._id, i])),
    addons: addons.map((transportUrl) => ({ transportUrl, manifest: { id: "kept" } })) as Array<{
      transportUrl: string;
      manifest: { id: string };
    }>,
    offline: false,
    /** The collection answers, but with nothing readable. */
    unreadable: false,
    /** Titles that can't be saved just now. */
    refuse: new Set<string>(),
    /** Add-ons whose manifest can't be fetched just now. */
    down: new Set<string>(),
    writes: 0,
    /** The login the Harbor account holds for Mum: gone once she signs out on any device. */
    accountKey: "key" as string | null,
  };
}

/** Mum holds the login and Dad uses it, each with a library of their own. */
function device(cloud: ReturnType<typeof stremio>) {
  const data = new Map<string, string>();
  const storage = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
  };
  const roster = [
    { id: "mum", isPrimary: true },
    { id: "dad", shareStremioWith: "mum" },
  ];
  const put = (key: string, value: unknown) => storage.setItem(key, JSON.stringify(value));
  put("harbor.profiles.v1", { activeId: "mum", profiles: roster });
  const specs = new Map<string, Spec>();
  const docs = new Map<string, Doc>();
  const shared: Array<{ id: string; onlyNewer: boolean }> = [];
  const online = () => {
    if (cloud.offline) throw new Error("offline");
  };
  const fakes: Record<string, unknown> = {
    react: { useSyncExternalStore: () => 0 },
    "@/lib/shared-login": sharedLogin,
    "./shared-login": sharedLogin,
    "@/lib/profile-sync/keyed-merge": keyed,
    "@/lib/profile-sync/watched-by-merge": watchedByMerge,
    "@/lib/profile-sync/id-map": { syncIdFor: (id: string) => id, localIdFor: (id: string) => id },
    "@/lib/profile-sync/roster-store": { readLocalRoster: () => roster },
    "@/lib/profile-sync/scheduler": { markSectionCleared: () => {} },
    "@/lib/profile-sync/sections": {
      isStructurallyEmpty: function empty(v: unknown): boolean {
        if (v == null) return true;
        return typeof v === "object" && Object.values(v as object).every(empty);
      },
    },
    "@/lib/profile-sync/sealed-section": {
      makeSealedSection: (spec: Spec) => {
        specs.set(spec.section, spec);
        const peek = async (id: string) => docs.get(`${spec.section} ${id}`) ?? null;
        return { adapter: {}, schedule: () => {}, peek };
      },
    },
    "@/lib/profile-sync/status": {
      getSyncStatus: () => ({ lastPullAt: 0 }),
      subscribeSyncStatus: () => () => {},
    },
    "./vault-section": { accountStremioKey: async () => cloud.accountKey },
    "@/lib/profile-sync/vault-keys": { usableVaultKey: async () => null },
    "@/lib/watched-by": { readWatchedByMap: () => ({}), replaceWatchedByMap: () => {} },
    "@/lib/secret-store": { secretsUnreadable: () => false },
    "@/lib/login-handover": {
      progressToShare: () => [{ id: "tt50", t: 5 }],
      shareProgress: async (_key: string, entries: Array<{ id: string }>, onlyNewer: boolean) => {
        if (cloud.offline) return false;
        for (const { id } of entries) shared.push({ id, onlyNewer });
        return true;
      },
    },
    "@/lib/storage-recovery": {
      setItemWithRecovery: (k: string, v: string) => (storage.setItem(k, v), true),
    },
    "@/lib/watchlist-cloud-id": {
      watchlistImdbId: async (id: string) => (id.startsWith("tt") ? id : null),
    },
    "@/lib/stremio": {
      ANIME_CLOUD_ID: /^(kitsu|mal|anilist|anidb):/,
      cloudWriteId: (id: string, imdb: string | null) =>
        id.startsWith("tt") ? id : (imdb ?? (id.startsWith("tmdb:") ? id : null)),
      invalidateLibraryCache: () => {},
      library: async () => (online(), [...cloud.library.values()]),
      saveStremioBookmark: async (_k: string, id: string, v: { name: string }, strict: boolean) => {
        online();
        assert.equal(strict, true, "a failure has to be heard");
        if (cloud.refuse.has(id)) throw new Error("refused");
        cloud.writes += 1;
        const known = cloud.library.get(id);
        cloud.library.set(id, {
          ...(known ?? { _id: id, name: v.name }),
          removed: false,
          temp: false,
        });
      },
    },
    "@/lib/addons": {
      getUserAddonsRaw: async () => (online(), cloud.unreadable ? null : cloud.addons.slice()),
      setUserAddonsRaw: async (_k: string, next: typeof cloud.addons) => {
        cloud.writes += 1;
        cloud.addons = next;
        return true;
      },
    },
    "@/lib/addon-store": {
      fetchManifestAt: async (url: string) => {
        if (cloud.down.has(url)) throw new Error("down");
        return { id: `id of ${url}` };
      },
    },
  };
  const real: Record<string, string> = {
    "@/lib/cw-profile": "cw-profile.ts",
    "./cw-profile": "cw-profile.ts",
    "@/lib/profile-library": "profile-library.ts",
    "@/lib/signed-out-progress": "signed-out-progress.ts",
    "./storage-recovery": "",
    "@/lib/addons-store/move-to-account": "addons-store/move-to-account.ts",
    "./reorder": "addons-store/reorder.ts",
    "./private-sections": "layout-sync/private-sections.ts",
    "./signed-out-stores": "layout-sync/signed-out-stores.ts",
  };
  const loaded = new Map<string, unknown>();
  const require = (name: string): unknown => {
    if (name in fakes) return fakes[name];
    if (name === "./storage-recovery") return fakes["@/lib/storage-recovery"];
    assert.ok(name in real, `Unexpected dependency: ${name}`);
    return load(real[name]);
  };
  const load = (path: string): unknown => {
    if (loaded.has(path)) return loaded.get(path);
    const code = ts.transpileModule(
      readFileSync(new URL(`../src/lib/${path}`, import.meta.url), "utf8"),
      { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
    ).outputText;
    const exports = {};
    loaded.set(path, exports);
    const window = { dispatchEvent: () => true, addEventListener: () => {} };
    new Function("require", "exports", "localStorage", "window", code)(
      require,
      exports,
      storage,
      window,
    );
    return exports;
  };
  const carry = load("layout-sync/signin-carry.ts") as Carry;
  const owners = load("profile-library.ts") as Library;
  const at = (id: string) => `sealed.library ${id}`;
  return {
    put,
    json: (key: string) => JSON.parse(storage.getItem(key) ?? "null"),
    carry,
    shared,
    owners: (id: string) => owners.readLibOwners(id),
    seal: (id: string): Doc => {
      const plain = specs.get("sealed.library")!.readPlain(id, docs.get(at(id)));
      const doc = JSON.parse(JSON.stringify(plain ?? {})) as Doc;
      docs.set(at(id), doc);
      return doc;
    },
    open: (id: string, doc: Doc) => {
      specs.get("sealed.library")!.applyPlain(id, doc);
      docs.set(at(id), doc);
    },
    signIn: () => put("harbor.auth.mum", { authKey: "key" }),
    signOut: () => storage.removeItem("harbor.auth.mum"),
  };
}

const title = (id: string, addedAt = 100) => ({ id, type: "movie", name: `New ${id}`, addedAt });
const url = (n: string) => `https://${n}.example/secret/manifest.json`;
const addon = (n: string) => ({ id: n, transportUrl: url(n), installedAt: 100 });
const listed = (doc: Doc, store: string) => Object.keys(doc[store]?.items ?? {}).sort();

test("titles and add-ons go into the account, over nothing, and only then leave the list", async () => {
  const cloud = stremio(
    [
      { _id: "tt1", name: "Already there", state: { timesWatched: 3 } },
      { _id: "tt2", name: "Taken out once", removed: true, state: { timesWatched: 1 } },
    ],
    [url("one")],
  );
  const d = device(cloud);
  d.carry.noteLogins();
  d.put(
    "harbor.watchlist.v1.mum",
    ["tt1", "tt2", "tt3", "tt4", "kitsu:5"].map((id) => title(id)),
  );
  d.put("harbor.installed-addons.mum", [addon("three"), addon("one"), addon("two")]);
  d.seal("mum");
  cloud.refuse.add("tt4");
  cloud.down.add(url("two"));
  d.signIn();
  d.carry.noteLogins();
  await d.carry.carryIntoStremio();

  assert.equal(cloud.library.get("tt1")!.name, "Already there");
  assert.deepEqual(cloud.library.get("tt2")!.state, { timesWatched: 1 });
  assert.equal(cloud.library.get("tt2")!.removed, false, "wanted since, so back in the library");
  assert.equal(cloud.library.get("tt3")!.name, "New tt3");
  assert.deepEqual(
    cloud.addons.map((a) => a.transportUrl),
    [url("one"), url("three")],
    "added after what is there",
  );
  assert.equal(cloud.addons[0].manifest.id, "kept");
  let doc = d.seal("mum");
  assert.deepEqual(listed(doc, "titles"), ["kitsu:5", "tt4"], "what did not get there stays");
  assert.deepEqual(Object.keys(doc.titles.gone).sort(), ["tt1", "tt2", "tt3"]);
  assert.deepEqual(listed(doc, "addons"), [url("two")]);
  assert.deepEqual(Object.keys(doc.addons.gone).sort(), [url("one"), url("three")]);
  assert.deepEqual(d.shared, [{ id: "tt50", onlyNewer: true }]);

  // The next pass finishes the rest, and nothing is sent twice.
  cloud.refuse.clear();
  cloud.down.clear();
  cloud.library.set("tt3", { _id: "tt3", removed: true });
  await d.carry.carryIntoStremio();
  doc = d.seal("mum");
  assert.deepEqual(listed(doc, "titles"), ["kitsu:5"]);
  assert.deepEqual(listed(doc, "addons"), []);
  assert.equal(cloud.library.get("tt3")!.removed, true, "taken out of Stremio since: stays out");
  assert.equal(d.shared.length, 1, "progress goes once");
  const writes = cloud.writes;
  await d.carry.carryIntoStremio();
  assert.equal(cloud.writes, writes);
  assert.deepEqual(d.json("harbor.signedout.v1"), {});
  assert.equal(d.json("harbor.watchlist.v1.mum").length, 5, "the device's own copy is left alone");
});

test("an account that could not be read is not written to, and nothing leaves the list", async () => {
  const cloud = stremio([], [url("one")]);
  const d = device(cloud);
  d.carry.noteLogins();
  d.put("harbor.watchlist.v1.mum", [title("tt1")]);
  d.put("harbor.installed-addons.mum", [addon("two")]);
  d.seal("mum");
  d.signIn();
  d.carry.noteLogins();
  cloud.offline = true;
  await d.carry.carryIntoStremio();
  cloud.offline = false;
  cloud.unreadable = true;
  cloud.refuse.add("tt1");
  await d.carry.carryIntoStremio();
  assert.equal(cloud.writes, 0);
  assert.equal(cloud.addons.length, 1);
  const doc = d.seal("mum");
  assert.deepEqual([listed(doc, "titles"), listed(doc, "addons")], [["tt1"], [url("two")]]);
  assert.deepEqual([doc.titles.gone, doc.addons.gone], [{}, {}]);
});

test("a second device that gets the sign-in carries what the account lists, to the same end", async () => {
  const cloud = stremio();
  const [a, b] = [device(cloud), device(cloud)];
  a.carry.noteLogins();
  a.put("harbor.watchlist.v1.mum", [title("tt1")]);
  a.put("harbor.installed-addons.mum", [addon("one")]);
  const doc = a.seal("mum");
  b.signIn();
  b.open("mum", doc);
  assert.equal(b.json("harbor.watchlist.v1.mum"), null, "a login's device shows Stremio's list");
  a.signIn();
  a.carry.noteLogins();
  await Promise.all([a.carry.carryIntoStremio(), b.carry.carryIntoStremio()]);
  await b.carry.carryIntoStremio();
  assert.deepEqual([...cloud.library.keys()], ["tt1"]);
  assert.ok(cloud.addons.every((x) => x.transportUrl === url("one")));
  for (const d of [a, b]) {
    const left = d.seal("mum");
    assert.deepEqual([listed(left, "titles"), listed(left, "addons")], [[], []]);
  }
  assert.deepEqual(b.shared, [], "it never kept progress without a login");
});

test("a sharing profile's titles become its own on the account, as if it had added them", async () => {
  const cloud = stremio([{ _id: "tt1", name: "Mum's" }]);
  const d = device(cloud);
  d.carry.noteLogins();
  d.put("harbor.watchlist.v1.dad", [title("tt1"), title("tt2")]);
  d.put("harbor.installed-addons.dad", [addon("stray")]);
  d.seal("dad");
  d.signIn();
  d.carry.noteLogins();
  await d.carry.carryIntoStremio();
  assert.deepEqual([d.owners("dad").tt1.on, d.owners("dad").tt2.on], [true, true]);
  assert.equal(d.owners("mum").tt1.on, true, "still in the library of the one who had it");
  assert.equal(d.owners("mum").tt2.on, false, "and what Dad brought isn't in it");
  assert.deepEqual(listed(d.seal("dad"), "titles"), []);
  assert.equal(cloud.addons.length, 0, "add-ons come from the profile holding the login only");
  assert.deepEqual(d.shared.length, 1, "Dad's progress stays apart, as it would with a login");
});

test("signed out again, the profile has its list back and the account is asked nothing", async () => {
  const cloud = stremio();
  const d = device(cloud);
  d.carry.noteLogins();
  d.put("harbor.watchlist.v1.mum", [title("tt1")]);
  d.seal("mum");
  d.signIn();
  d.carry.noteLogins();
  await d.carry.carryIntoStremio();
  assert.deepEqual(listed(d.seal("mum"), "titles"), []);
  d.signOut();
  d.carry.noteLogins();
  const doc = d.seal("mum");
  assert.deepEqual(listed(doc, "titles"), ["tt1"], "still shown here, so still the profile's");
  assert.deepEqual(doc.titles.gone, {});
  const writes = cloud.writes;
  await d.carry.carryIntoStremio();
  assert.equal(cloud.writes, writes);
});

test("a device still signed in leaves the lists of one that signed out alone", async () => {
  const cloud = stremio([], [url("one")]);
  const [out, still] = [device(cloud), device(cloud)];
  out.put("harbor.watchlist.v1.mum", [title("tt1")]);
  out.put("harbor.installed-addons.mum", [addon("two")]);
  still.signIn();
  still.carry.noteLogins();
  cloud.accountKey = null;
  still.open("mum", out.seal("mum"));
  await still.carry.carryIntoStremio();
  assert.equal(cloud.writes, 0);
  const doc = still.seal("mum");
  assert.deepEqual([listed(doc, "titles"), listed(doc, "addons")], [["tt1"], [url("two")]]);
  assert.deepEqual([doc.titles.gone, doc.addons.gone], [{}, {}]);

  // Signed in again there, the account has the login back and both carry on as one.
  cloud.accountKey = "key";
  await still.carry.carryIntoStremio();
  assert.deepEqual([...cloud.library.keys()], ["tt1"]);
});
