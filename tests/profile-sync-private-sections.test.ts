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

type Spec = {
  section: string;
  readPlain: (profileId: string, before?: unknown) => unknown;
  applyPlain: (profileId: string, payload: unknown) => void;
  fit?: (
    plain: unknown,
    budget: number,
    sizeOf: (plain: unknown) => Promise<number>,
  ) => Promise<{ payload: unknown; dropped: number } | null>;
};

/**
 * One device: its own storage, and the sealed sections' plain sides as the real module
 * builds them. Sealing itself is covered in profile-sync-sealed-section.test.ts; here the
 * "wire" is the payload, round-tripped through JSON.
 */
function device(
  roster: Array<{ id: string; isPrimary?: boolean; shareStremioWith?: string }>,
  idMap: Record<string, string>,
  // Profiles with a Stremio session of their own; left out, all of them have one.
  signedIn = roster.map((p) => p.id),
) {
  const data = new Map<string, string>();
  const storage = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
  };
  const use = (id: string) =>
    storage.setItem("harbor.profiles.v1", JSON.stringify({ activeId: id, profiles: roster }));
  use(roster[0].id);
  const signIn = (id: string) =>
    storage.setItem(`harbor.auth.${id}`, JSON.stringify({ authKey: `key-${id}` }));
  signedIn.forEach(signIn);
  const load = (path: string, require: (name: string) => unknown) => {
    const output = ts.transpileModule(readFileSync(new URL(path, import.meta.url), "utf8"), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
    }).outputText;
    const exports = {};
    new Function("require", "exports", "localStorage", output)(require, exports, storage);
    return exports;
  };
  const recovery = {
    setItemWithRecovery: (k: string, v: string) => {
      storage.setItem(k, v);
      return true;
    },
  };
  const cwProfile = load("../src/lib/cw-profile.ts", () => ({}));
  const specs = new Map<string, Spec>();
  const last = new Map<string, unknown>();
  const events: string[] = [];
  const cleared: string[] = [];
  const libOwners = new Map<string, Record<string, { on: boolean; t: number }>>();
  let watchedBy: Record<string, { p: string; t: number }> = {};
  const mocks: Record<string, unknown> = {
    "@/lib/cw-profile": cwProfile,
    "./signed-out-stores": load("../src/lib/layout-sync/signed-out-stores.ts", (name) =>
      name === "@/lib/cw-profile" ? cwProfile : recovery,
    ),
    "@/lib/profile-library": {
      LIB_OWNER_MAX: 1200,
      mergeLibOwners: (a: object, b: object) => ({ ...a, ...b }),
      normalizeLibOwners: (v: unknown) => (v && typeof v === "object" ? v : {}),
      readLibOwners: (id: string) => libOwners.get(id) ?? {},
      replaceLibOwners: (id: string, next: Record<string, { on: boolean; t: number }>) => {
        libOwners.set(id, next);
        return true;
      },
    },
    "@/lib/profile-sync/id-map": {
      syncIdFor: (id: string) => idMap[id] ?? null,
      localIdFor: (sid: string) => Object.keys(idMap).find((k) => idMap[k] === sid) ?? null,
    },
    "@/lib/profile-sync/keyed-merge": keyed,
    "@/lib/profile-sync/roster-store": { readLocalRoster: () => roster },
    "@/lib/profile-sync/scheduler": {
      markSectionCleared: (section: string) => cleared.push(section),
    },
    "@/lib/profile-sync/sealed-section": {
      makeSealedSection: (spec: Spec) => {
        specs.set(spec.section, spec);
        return {
          adapter: { section: spec.section },
          schedule: () => {},
          peek: async (id: string) => last.get(`${spec.section} ${id}`) ?? null,
        };
      },
    },
    "@/lib/profile-sync/sections": {
      isStructurallyEmpty: function empty(v: unknown): boolean {
        if (v == null) return true;
        if (typeof v !== "object") return false;
        return Object.values(v as object).every(empty);
      },
    },
    "@/lib/profile-sync/vault-keys": { usableVaultKey: async () => new Uint8Array(32) },
    "@/lib/profile-sync/watched-by-merge": watchedByMerge,
    "@/lib/shared-login": sharedLogin,
    "@/lib/storage-recovery": recovery,
    "@/lib/watched-by": {
      readWatchedByMap: () => watchedBy,
      replaceWatchedByMap: (next: typeof watchedBy) => void (watchedBy = next),
    },
  };
  const output = ts.transpileModule(
    readFileSync(new URL("../src/lib/layout-sync/private-sections.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const module = {
    exports: {} as typeof import("../src/lib/layout-sync/private-sections.ts") & {
      privateSections: Record<string, { write: Function }>;
    },
  };
  new Function("require", "module", "exports", "localStorage", "window", "CustomEvent", output)(
    (name: string) => {
      assert.ok(name in mocks, `Unexpected dependency: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
    storage,
    { dispatchEvent: (e: { type: string }) => events.push(e.type) },
    class {
      type: string;
      constructor(type: string) {
        this.type = type;
      }
    },
  );
  const json = (key: string) => JSON.parse(storage.getItem(key) ?? "null");
  return {
    storage,
    events,
    cleared,
    libOwners,
    json,
    use,
    signIn,
    signOut: (id: string) => storage.removeItem(`harbor.auth.${id}`),
    api: module.exports,
    sections: module.exports.privateSections,
    watchedBy: () => watchedBy,
    setWatchedBy: (next: typeof watchedBy) => void (watchedBy = next),
    /** What this device seals. As in sealed-section.ts, it is given the document it replaces. */
    send: (section: string, id: string) => {
      const at = `${section} ${id}`;
      const plain = specs.get(section)!.readPlain(id, last.get(at)) ?? null;
      const doc = JSON.parse(JSON.stringify(plain));
      if (doc && Object.keys(doc).length > 0) last.set(at, doc);
      return doc;
    },
    receive: (section: string, id: string, payload: unknown) => {
      specs.get(section)!.applyPlain(id, payload);
      last.set(`${section} ${id}`, payload);
    },
    /** The section's trimming, with the plain JSON length standing in for the sealed size. */
    fit: (section: string, plain: unknown, budget: number) =>
      specs.get(section)!.fit?.(plain, budget, async (p) => JSON.stringify(p).length) ?? null,
  };
}

// The same two profiles on both devices; local ids differ, syncIds agree.
const mac = () =>
  device([{ id: "m-mum", isPrimary: true }, { id: "m-kid" }], {
    "m-mum": "s-mum",
    "m-kid": "s-kid",
  });
const tv = () =>
  device([{ id: "t-mum", isPrimary: true }, { id: "t-kid" }], {
    "t-mum": "s-mum",
    "t-kid": "s-kid",
  });

test("a profile's Continue Watching and resume points reach its other device", () => {
  const a = mac();
  const b = tv();
  a.storage.setItem(
    "harbor.localcw.private.v1.m-kid",
    JSON.stringify({
      tt1: { id: "tt1", type: "movie", name: "Film", positionMs: 5, durationMs: 9, t: 100 },
    }),
  );
  a.storage.setItem("harbor.resume.private.v1.m-kid", JSON.stringify({ tt1: { ms: 5, t: 100 } }));
  b.storage.setItem(
    "harbor.localcw.private.v1.t-kid",
    JSON.stringify({
      tt2: { id: "tt2", type: "series", name: "Show", positionMs: 1, durationMs: 9, t: 50 },
    }),
  );

  b.receive("sealed.watching", "t-kid", a.send("sealed.watching", "m-kid"));
  assert.deepEqual(Object.keys(b.json("harbor.localcw.private.v1.t-kid")).sort(), ["tt1", "tt2"]);
  assert.deepEqual(b.json("harbor.resume.private.v1.t-kid"), { tt1: { ms: 5, t: 100 } });
  assert.ok(b.events.includes("harbor:profile-watching-synced"));
  assert.ok(b.events.includes("harbor:continue-watching-updated"));
  // Nothing of the kid's lands on the other profile.
  assert.equal(b.storage.getItem("harbor.localcw.private.v1.t-mum"), null);
});

test("a title finished on one device leaves Continue Watching on the other", () => {
  const a = mac();
  const b = tv();
  const entry = (id: string, t: number) => ({
    id,
    type: "movie",
    name: id,
    positionMs: 1,
    durationMs: 9,
    t,
  });
  a.storage.setItem(
    "harbor.localcw.private.v1.m-kid",
    JSON.stringify({ tt1: entry("tt1", 100), tt2: entry("tt2", 110) }),
  );
  b.receive("sealed.watching", "t-kid", a.send("sealed.watching", "m-kid"));

  a.storage.setItem("harbor.localcw.private.v1.m-kid", JSON.stringify({ tt2: entry("tt2", 110) }));
  b.receive("sealed.watching", "t-kid", a.send("sealed.watching", "m-kid"));
  assert.deepEqual(Object.keys(b.json("harbor.localcw.private.v1.t-kid")), ["tt2"]);
});

test("the last title finished leaves Continue Watching everywhere, and a sign-out removes nothing", () => {
  const a = mac();
  const b = tv();
  const cw = (t: number) => ({
    id: "tt1",
    type: "movie",
    name: "Film",
    positionMs: 1,
    durationMs: 9,
    t,
  });
  a.storage.setItem("harbor.localcw.private.v1.m-kid", JSON.stringify({ tt1: cw(100) }));
  b.receive("sealed.watching", "t-kid", a.send("sealed.watching", "m-kid"));
  const older = b.send("sealed.watching", "t-kid");

  // Finished on the Mac: its store is now empty, and an older copy does not bring it back.
  a.storage.setItem("harbor.localcw.private.v1.m-kid", JSON.stringify({}));
  a.receive("sealed.watching", "m-kid", older);
  assert.deepEqual(a.json("harbor.localcw.private.v1.m-kid"), {});
  const sent = a.send("sealed.watching", "m-kid");
  assert.ok(sent && "tt1" in sent.cw.gone, "the removal is sent although nothing is left");
  b.receive("sealed.watching", "t-kid", sent);
  assert.deepEqual(b.json("harbor.localcw.private.v1.t-kid"), {});

  // A sign-out deletes the store itself: that is not read as removing anything.
  const c = mac();
  c.storage.setItem("harbor.resume.private.v1.m-kid", JSON.stringify({ tt2: { ms: 5, t: 50 } }));
  c.send("sealed.watching", "m-kid");
  c.storage.removeItem("harbor.resume.private.v1.m-kid");
  assert.deepEqual(c.send("sealed.watching", "m-kid")?.resume?.gone ?? {}, {});
});

test("watched marks travel for a sharing profile and never for the primary", () => {
  const a = mac();
  const b = tv();
  a.storage.setItem("harbor.manualwatched.v1.m-kid", JSON.stringify(["tt1|1|1", "tt1|1|2"]));
  a.storage.setItem("harbor.moviewatched.v1.m-kid", JSON.stringify(["tt9"]));
  a.storage.setItem("harbor.manualwatched.v1.m-mum", JSON.stringify(["tt5|1|1"]));

  b.receive("sealed.watched", "t-kid", a.send("sealed.watched", "m-kid"));
  assert.deepEqual(b.json("harbor.manualwatched.v1.t-kid").sort(), ["tt1|1|1", "tt1|1|2"]);
  assert.deepEqual(b.json("harbor.moviewatched.v1.t-kid"), ["tt9"]);
  assert.ok(b.events.includes("harbor:watched-changed"));

  assert.equal(a.send("sealed.watched", "m-mum"), null);
  b.receive("sealed.watched", "t-mum", { episodes: { items: { "tt5|1|1": { t: 1 } }, gone: {} } });
  assert.equal(b.storage.getItem("harbor.manualwatched.v1.t-mum"), null);
});

test("a film another device removes loses its mark time here, and a film that stays keeps it", () => {
  const a = mac();
  const b = tv();
  a.storage.setItem("harbor.moviewatched.v1.m-kid", JSON.stringify(["tt9", "tt8"]));
  b.receive("sealed.watched", "t-kid", a.send("sealed.watched", "m-kid"));
  b.storage.setItem("harbor.moviewatched.at.v1.t-kid", JSON.stringify({ tt9: 111, tt8: 222 }));

  a.storage.setItem("harbor.moviewatched.v1.m-kid", JSON.stringify(["tt8"]));
  b.receive("sealed.watched", "t-kid", a.send("sealed.watched", "m-kid"));
  assert.deepEqual(b.json("harbor.moviewatched.v1.t-kid"), ["tt8"]);
  assert.deepEqual(b.json("harbor.moviewatched.at.v1.t-kid"), { tt8: 222 });

  // The last film going leaves no empty times store behind.
  a.storage.setItem("harbor.moviewatched.v1.m-kid", JSON.stringify([]));
  b.receive("sealed.watched", "t-kid", a.send("sealed.watched", "m-kid"));
  assert.equal(b.storage.getItem("harbor.moviewatched.at.v1.t-kid"), null);
});

test("library tags are merged per title, the later record winning", () => {
  const a = mac();
  const b = tv();
  a.libOwners.set("m-kid", { tt1: { on: true, t: 10 }, tt2: { on: false, t: 30 } });
  b.libOwners.set("t-kid", { tt2: { on: true, t: 20 }, tt3: { on: true, t: 5 } });
  b.receive("sealed.library", "t-kid", a.send("sealed.library", "m-kid"));
  assert.deepEqual(b.libOwners.get("t-kid"), {
    tt1: { on: true, t: 10 },
    tt2: { on: false, t: 30 },
    tt3: { on: true, t: 5 },
  });
});

test("who watched what crosses as syncIds and lands on this device's profile ids", () => {
  const a = mac();
  const b = tv();
  a.setWatchedBy({ tt1: { p: "m-kid", t: 10 }, tt2: { p: "unknown-profile", t: 11 } });
  const sent = a.send("sealed.watchedby", "");
  assert.deepEqual(sent, { tt1: { p: "s-kid", t: 10 } });
  b.receive("sealed.watchedby", "", sent);
  assert.deepEqual(b.watchedBy(), { tt1: { p: "t-kid", t: 10 } });
});

test("tags an older build left unsealed are taken in once, never sent, and cleared", async () => {
  const b = tv();
  assert.equal(b.sections.library.read("t-kid"), null);
  b.sections.library.write("t-kid", { tt1: { on: true, t: 10 } });
  assert.deepEqual(b.libOwners.get("t-kid"), { tt1: { on: true, t: 10 } });
  await new Promise((r) => setTimeout(r, 0));
  assert.deepEqual(b.cleared, ["library"]);
  // An already cleared document asks for nothing more.
  b.sections.library.write("t-kid", null);
  await new Promise((r) => setTimeout(r, 0));
  assert.equal(b.cleared.length, 1);
});

test("every sealed section trims its oldest history to fit, rather than going whole or not at all", async () => {
  const a = mac();
  const cw: Record<string, unknown> = {};
  for (let i = 0; i < 80; i += 1) {
    cw[`tt${i}`] = {
      id: `tt${i}`,
      type: "movie",
      name: `Film ${i}`,
      positionMs: 1,
      durationMs: 9,
      t: 1000 + i,
    };
  }
  a.storage.setItem("harbor.localcw.private.v1.m-kid", JSON.stringify(cw));
  const plain = a.send("sealed.watching", "m-kid");
  assert.equal(Object.keys(plain.cw.items).length, 80, "no count cap: everything that fits goes");
  const budget = Math.floor(JSON.stringify(plain).length / 2);
  const fit = await a.fit("sealed.watching", plain, budget);
  assert.ok(fit && fit.dropped > 0 && JSON.stringify(fit.payload).length <= budget);
  const kept = Object.keys((fit.payload as typeof plain).cw.items);
  assert.ok(kept.includes("tt79") && !kept.includes("tt0"), "the newest stay");

  for (const section of ["sealed.library", "sealed.watched"]) {
    assert.ok(await a.fit(section, { s: { items: { x: { t: 1 } }, gone: {} } }, 1000));
  }

  const who: Record<string, { p: string; t: number }> = {};
  for (let i = 0; i < 50; i += 1) who[`tt${i}`] = { p: "s-kid", t: i };
  const whoFit = await a.fit("sealed.watchedby", who, Math.floor(JSON.stringify(who).length / 2));
  const whoKept = whoFit?.payload as typeof who;
  assert.ok(whoKept && "tt49" in whoKept && !("tt0" in whoKept));
  assert.deepEqual(whoKept.tt49, { p: "s-kid", t: 49 });
});

test("a set store holding something that is not a list is not there, so it records no removals", () => {
  const a = mac();
  const key = "harbor.watchedFlag.v1.m-kid";
  const sendList = () => {
    a.storage.setItem(key, JSON.stringify(["tt1", "tt2"]));
    return a.send("sealed.watched", "m-kid");
  };
  assert.deepEqual(Object.keys(sendList().flags.items).sort(), ["tt1", "tt2"]);

  for (const stored of ["null", "{}", '"x"', "7"]) {
    sendList();
    a.storage.setItem(key, stored);
    const after = a.send("sealed.watched", "m-kid");
    assert.deepEqual(after.flags?.gone ?? {}, {}, `${stored} is not an emptied store`);
  }

  // A real empty list is present and does record the removals.
  sendList();
  a.storage.setItem(key, "[]");
  assert.deepEqual(Object.keys(a.send("sealed.watched", "m-kid").flags.gone).sort(), [
    "tt1",
    "tt2",
  ]);
});

const TITLES = "harbor.watchlist.v1.";
const ADDONS = "harbor.installed-addons.";
const film = (id: string, addedAt: number, more: object = {}) => ({
  id,
  type: "movie",
  name: `Film ${id}`,
  addedAt,
  ...more,
});
const addon = (n: string, installedAt: number, more: object = {}) => ({
  id: `addon.${n}`,
  transportUrl: `https://${n}.example/key/manifest.json`,
  installedAt,
  ...more,
});
const urlOf = (n: string) => addon(n, 0).transportUrl;

/** Two devices of a household with no Stremio login; Dad uses whatever login Mum has. */
const signedOut = (p: string, signedIn: string[] = []) =>
  device(
    [
      { id: `${p}-mum`, isPrimary: true },
      { id: `${p}-dad`, shareStremioWith: `${p}-mum` },
    ],
    { [`${p}-mum`]: "s-mum", [`${p}-dad`]: "s-dad" },
    signedIn,
  );
type Device = ReturnType<typeof signedOut>;
const put = (d: Device, key: string, value: unknown) =>
  d.storage.setItem(key, JSON.stringify(value));
/** Runs both ways until neither device has anything new, as reseals and pulls do. */
function settle(a: Device, b: Device, section: string, who: string) {
  for (let round = 0; round < 4; round += 1) {
    b.receive(section, `b-${who}`, a.send(section, `a-${who}`));
    a.receive(section, `a-${who}`, b.send(section, `b-${who}`));
  }
  const [mine, theirs] = [a.send(section, `a-${who}`), b.send(section, `b-${who}`)];
  assert.deepEqual(mine, theirs, "both seal the same document, so neither goes on sending");
  return mine;
}

test("without a Stremio login the watchlist travels, a removal too, and extras stay behind", () => {
  const a = signedOut("a");
  const b = signedOut("b");
  put(a, `${TITLES}a-dad`, [
    film("tt1", 100, { poster: "https://img.example/1.jpg", imdbId: "tt1", videos: [{ id: "v" }] }),
    film("tmdb:tv:2", 200, { type: "series", poster: "data:image/png;base64,AAAA", imdbId: null }),
  ]);
  const doc = a.send("sealed.library", "a-dad");
  assert.deepEqual(doc.titles.items, {
    tt1: {
      t: 100,
      v: {
        id: "tt1",
        type: "movie",
        name: "Film tt1",
        poster: "https://img.example/1.jpg",
        imdbId: "tt1",
        addedAt: 100,
      },
    },
    "tmdb:tv:2": {
      t: 200,
      v: { id: "tmdb:tv:2", type: "series", name: "Film tmdb:tv:2", addedAt: 200 },
    },
  });
  put(b, `${TITLES}b-dad`, [film("tt1", 50, { videos: [{ id: "mine" }] }), film("tt3", 300)]);
  settle(a, b, "sealed.library", "dad");
  assert.deepEqual(
    b.json(`${TITLES}b-dad`).map((e: { id: string }) => e.id),
    ["tt1", "tt3", "tmdb:tv:2"],
  );
  assert.deepEqual(b.json(`${TITLES}b-dad`)[0].videos, [{ id: "mine" }], "its own extras stay");
  assert.equal(b.storage.getItem(`${TITLES}b-mum`), null, "nobody else's list is touched");
  assert.ok(b.events.includes("harbor:profile-library-synced"));

  put(b, `${TITLES}b-dad`, []);
  settle(a, b, "sealed.library", "dad");
  assert.deepEqual(a.json(`${TITLES}a-dad`), [], "the last one removed is removed everywhere");
});

test("the add-ons travel in order with the profile holding the login, manifests staying put", () => {
  const a = signedOut("a");
  const b = signedOut("b");
  put(a, `${ADDONS}a-mum`, [
    addon("one", 10, { manifest: { id: "addon.one", name: "One", resources: ["stream"] } }),
    addon("two", 20, { manifest: { id: "addon.two", name: "Two" } }),
  ]);
  put(a, `${ADDONS}a-dad`, [addon("stray", 5)]);
  const doc = a.send("sealed.library", "a-mum");
  assert.deepEqual(doc.addons.items[urlOf("one")], {
    t: 10,
    v: { transportUrl: urlOf("one"), id: "addon.one", name: "One", order: 0 },
  });
  assert.equal(JSON.stringify(doc).includes("resources"), false);
  assert.deepEqual(a.send("sealed.library", "a-dad"), {}, "a profile sharing the login sends none");

  settle(a, b, "sealed.library", "mum");
  const order = (d: Device, id: string) =>
    d.json(`${ADDONS}${id}`).map((x: { id: string }) => x.id);
  assert.deepEqual(order(b, "b-mum"), ["addon.one", "addon.two"]);
  assert.equal(b.json(`${ADDONS}b-mum`)[0].name, "One");
  assert.ok(b.events.includes("harbor:addons-changed"));

  // Moved on one device, one taken out and one put in on the other.
  const [one, two] = a.json(`${ADDONS}a-mum`);
  put(a, `${ADDONS}a-mum`, [
    { ...two, changedAt: 500 },
    { ...one, changedAt: 500 },
  ]);
  settle(a, b, "sealed.library", "mum");
  assert.deepEqual(order(b, "b-mum"), ["addon.two", "addon.one"]);
  put(b, `${ADDONS}b-mum`, [...b.json(`${ADDONS}b-mum`).slice(1), addon("three", 600)]);
  settle(a, b, "sealed.library", "mum");
  assert.deepEqual(order(a, "a-mum"), ["addon.one", "addon.three"]);
  assert.equal(a.json(`${ADDONS}a-mum`)[0].manifest.name, "One", "its manifest is still there");
});

test("an arranged add-on list shows an order that arrives", () => {
  const b = signedOut("b");
  put(b, `${ADDONS}b-mum`, [addon("one", 10), addon("two", 20)]);
  put(b, "harbor.addonOrder", [urlOf("one"), "https://other.example/manifest.json", urlOf("two")]);
  const v = (n: string, order: number) => ({
    t: 900,
    v: { transportUrl: urlOf(n), id: `addon.${n}`, name: n, order },
  });
  b.receive("sealed.library", "b-mum", {
    addons: { items: { [urlOf("two")]: v("two", 0), [urlOf("one")]: v("one", 1) }, gone: {} },
  });
  assert.deepEqual(b.json("harbor.addonOrder"), [
    urlOf("two"),
    "https://other.example/manifest.json",
    urlOf("one"),
  ]);
});

test("a Stremio login or a missing store removes nothing on the other device", () => {
  const a = signedOut("a");
  const b = signedOut("b");
  put(a, `${TITLES}a-mum`, [film("tt1", 100)]);
  put(a, `${ADDONS}a-mum`, [addon("one", 10)]);
  settle(a, b, "sealed.library", "mum");

  // Signed in: its own lists are Stremio's now. What the account holds is handed on as it is.
  a.signIn("a-mum");
  put(a, `${TITLES}a-mum`, []);
  put(a, `${ADDONS}a-mum`, []);
  a.libOwners.set("a-mum", { tt9: { on: true, t: 5 } });
  const signedIn = a.send("sealed.library", "a-mum");
  assert.ok(signedIn.titles.items.tt1 && signedIn.addons.items[urlOf("one")]);
  assert.deepEqual([signedIn.titles.gone, signedIn.addons.gone], [{}, {}]);
  b.receive("sealed.library", "b-mum", signedIn);
  assert.equal(b.json(`${TITLES}b-mum`).length, 1);
  // Nothing is applied under a login either.
  put(b, `${TITLES}b-mum`, [...b.json(`${TITLES}b-mum`), film("tt2", 200)]);
  a.receive("sealed.library", "a-mum", b.send("sealed.library", "b-mum"));
  assert.deepEqual(a.json(`${TITLES}a-mum`), []);

  // Signed out again with the store cleared: not there is not emptied, and it comes back.
  a.signOut("a-mum");
  a.storage.removeItem(`${TITLES}a-mum`);
  a.storage.removeItem(`${ADDONS}a-mum`);
  settle(a, b, "sealed.library", "mum");
  assert.deepEqual(b.json(`${TITLES}b-mum`).length, 2);
  assert.deepEqual(a.json(`${TITLES}a-mum`).length, 2);
  assert.equal(a.json(`${ADDONS}a-mum`).length, 1);
});

test("entries that make no sense are not stored, and not taken from the account either", () => {
  const b = signedOut("b");
  const odd = { tt1: { t: 5, v: { id: "tt2", type: "movie" } }, tt3: { t: 5, v: "x" } };
  b.receive("sealed.library", "b-mum", { titles: { items: odd, gone: {} } });
  assert.equal(b.storage.getItem(`${TITLES}b-mum`), null);
  put(b, `${TITLES}b-mum`, [film("tt4", 10)]);
  const sent = b.send("sealed.library", "b-mum").titles;
  assert.deepEqual(Object.keys(sent.items).sort(), ["tt1", "tt3", "tt4"]);
  assert.deepEqual(sent.gone, {});
});

test("the primary's watched marks travel only while there is no Stremio login", () => {
  const a = signedOut("a");
  const b = signedOut("b");
  put(a, "harbor.moviewatched.v1.a-mum", ["tt1"]);
  settle(a, b, "sealed.watched", "mum");
  assert.deepEqual(b.json("harbor.moviewatched.v1.b-mum"), ["tt1"]);
  a.signIn("a-mum");
  assert.equal(a.send("sealed.watched", "a-mum"), null);
  a.receive("sealed.watched", "a-mum", { movies: { items: { tt2: { t: 9 } }, gone: {} } });
  assert.deepEqual(a.json("harbor.moviewatched.v1.a-mum"), ["tt1"]);
});

test("Continue Watching of the only profile travels without a Stremio login", () => {
  const roster = (id: string) => device([{ id, isPrimary: true }], { [id]: "s-mum" }, []) as Device;
  const [a, b] = [roster("a-mum"), roster("b-mum")];
  put(a, "harbor.localcw.private.v1.a-mum", { tt1: film("tt1", 0, { t: 100 }) });
  settle(a, b, "sealed.watching", "mum");
  assert.ok(b.json("harbor.localcw.private.v1.b-mum").tt1);
  // A device whose stores were cleared hands on what the account still has.
  a.storage.removeItem("harbor.localcw.private.v1.a-mum");
  put(a, "harbor.sync.shadow.cw.a-mum", { seen: {}, gone: {} });
  put(a, "harbor.localcw.private.v1.a-mum", { tt2: film("tt2", 0, { t: 200 }) });
  assert.deepEqual(Object.keys(a.send("sealed.watching", "a-mum").cw.items).sort(), ["tt1", "tt2"]);
});
