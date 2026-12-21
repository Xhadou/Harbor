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
  readPlain: (profileId: string) => unknown;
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
function device(roster: Array<{ id: string; isPrimary?: boolean }>, idMap: Record<string, string>) {
  const data = new Map<string, string>();
  const storage = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
  };
  const specs = new Map<string, Spec>();
  const events: string[] = [];
  const cleared: string[] = [];
  const libOwners = new Map<string, Record<string, { on: boolean; t: number }>>();
  let watchedBy: Record<string, { p: string; t: number }> = {};
  const mocks: Record<string, unknown> = {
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
        return { adapter: { section: spec.section }, schedule: () => {} };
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
    "@/lib/storage-recovery": {
      setItemWithRecovery: (k: string, v: string) => {
        storage.setItem(k, v);
        return true;
      },
    },
    "@/lib/watched-by": {
      readWatchedByMap: () => watchedBy,
      replaceWatchedByMap: (next: typeof watchedBy) => void (watchedBy = next),
    },
  };
  const output = ts.transpileModule(
    readFileSync(new URL("../src/lib/layout-sync/private-sections.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const module = { exports: {} as { privateSections: Record<string, { write: Function }> } };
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
    sections: module.exports.privateSections,
    watchedBy: () => watchedBy,
    setWatchedBy: (next: typeof watchedBy) => void (watchedBy = next),
    send: (section: string, id: string) =>
      JSON.parse(JSON.stringify(specs.get(section)!.readPlain(id) ?? null)),
    receive: (section: string, id: string, payload: unknown) =>
      specs.get(section)!.applyPlain(id, payload),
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
