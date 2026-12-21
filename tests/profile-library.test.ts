// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

type CwProfile = typeof import("../src/lib/cw-profile.ts");
type Library = typeof import("../src/lib/profile-library.ts");

function memoryStorage() {
  const data = new Map<string, string>();
  return {
    data,
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
  };
}

function load<T>(path: string, mocks: Record<string, unknown>, storage: unknown): T {
  const output = ts.transpileModule(readFileSync(new URL(path, import.meta.url), "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const module = { exports: {} };
  new Function("require", "module", "exports", "localStorage", "window", output)(
    (name: string) => {
      assert.ok(name in mocks, `Unexpected dependency: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
    storage,
    undefined,
  );
  return module.exports as T;
}

/** Mum is primary; Kid and Dad share Mum's Stremio login. */
function household(opts: { separate?: boolean; active?: string } = {}) {
  const storage = memoryStorage();
  storage.setItem(
    "harbor.profiles.v1",
    JSON.stringify({
      activeId: opts.active ?? "mum",
      profiles: [
        { id: "mum", isPrimary: true },
        { id: "kid", shareStremioWith: "mum" },
        { id: "dad", shareStremioWith: "mum" },
      ],
    }),
  );
  storage.setItem("harbor.auth.mum", JSON.stringify({ authKey: "key-mum" }));
  storage.setItem(
    "harbor.settings.shared",
    JSON.stringify({ libraryPerProfile: opts.separate ?? true, _libraryPerProfileV1: true }),
  );
  // The sealed library section reseals from these notices; each is one profile's change.
  const notices = { count: 0 };
  const cw = load<CwProfile>("../src/lib/cw-profile.ts", {}, storage);
  const lib = load<Library>(
    "../src/lib/profile-library.ts",
    {
      react: { useSyncExternalStore: () => 0 },
      "@/lib/cw-profile": cw,
      "@/lib/storage-recovery": {
        setItemWithRecovery: (k: string, v: string) => {
          storage.setItem(k, v);
          return true;
        },
      },
    },
    storage,
  );
  const cloud = new Set<string>();
  lib.setLibraryCloudProbe((id) => cloud.has(id));
  /** As "Set as primary" leaves the roster: the role moves, the links stay. */
  const handPrimaryTo = (id: string) => {
    const roster = JSON.parse(storage.getItem("harbor.profiles.v1")!);
    for (const p of roster.profiles) p.isPrimary = p.id === id;
    storage.setItem("harbor.profiles.v1", JSON.stringify(roster));
  };
  const become = (id: string) => {
    const roster = JSON.parse(storage.getItem("harbor.profiles.v1")!);
    storage.setItem("harbor.profiles.v1", JSON.stringify({ ...roster, activeId: id }));
  };
  lib.subscribeLibOwners(() => void (notices.count += 1));
  return { storage, cw, lib, cloud, notices, become, handPrimaryTo };
}

test("with separation off every profile sees the whole shared library", () => {
  const h = household({ separate: false, active: "kid" });
  assert.equal(h.cw.separateLibraryScope(), null);
  assert.equal(h.lib.ownsLibraryItem(["tt1"]), true);
  h.lib.recordLibraryOwnership(["tt1"], false);
  assert.equal(h.storage.data.size, 3, "no records are written while it is off");
});

test("untagged titles stay with the primary and other profiles start empty", () => {
  const h = household();
  assert.equal(h.lib.ownsLibraryItem(["tt1"]), true);
  h.become("kid");
  assert.equal(h.lib.ownsLibraryItem(["tt1"]), false);
  assert.equal(h.lib.libraryHeldByOthers(["tt1"]), true, "the primary still has it");
});

test("a title one profile adds shows only for that profile", () => {
  const h = household({ active: "kid" });
  h.lib.recordLibraryOwnership(["tt2"], true);
  assert.equal(h.lib.ownsLibraryItem(["tt2"]), true);
  assert.equal(h.notices.count, 2, "the primary's absence and the kid's own record");
  h.become("mum");
  assert.equal(h.lib.ownsLibraryItem(["tt2"]), false);
  h.become("dad");
  assert.equal(h.lib.ownsLibraryItem(["tt2"]), false);
});

test("adding a title the primary already has in the cloud keeps it for the primary", () => {
  const h = household({ active: "kid" });
  h.cloud.add("tt3");
  h.lib.recordLibraryOwnership(["tt3"], true);
  assert.equal(h.lib.ownsLibraryItem(["tt3"]), true);
  h.become("mum");
  assert.equal(h.lib.ownsLibraryItem(["tt3"]), true);
  assert.equal(h.notices.count, 2, "the primary's pin and the kid's own record");
});

test("removing a shared title hides it here and leaves the cloud copy to the other profile", () => {
  const h = household({ active: "kid" });
  h.cloud.add("tt4");
  h.lib.recordLibraryOwnership(["tt4"], true);
  h.lib.recordLibraryOwnership(["tt4"], false);
  assert.equal(h.lib.ownsLibraryItem(["tt4"]), false);
  assert.equal(h.lib.libraryHeldByOthers(["tt4"]), true);
  h.become("mum");
  h.lib.recordLibraryOwnership(["tt4"], false);
  assert.equal(h.lib.libraryHeldByOthers(["tt4"]), false, "nobody has it: the cloud copy can go");
});

test("a title one profile adds and removes again doesn't fall to the primary", () => {
  const h = household({ active: "kid" });
  h.lib.recordLibraryOwnership(["tt5"], true);
  h.lib.recordLibraryOwnership(["tt5"], false);
  assert.equal(h.lib.libraryHeldByOthers(["tt5"]), false, "the cloud copy can go");
  h.become("mum");
  assert.equal(h.lib.ownsLibraryItem(["tt5"]), false);
  // The primary adding it later still makes it theirs.
  h.lib.recordLibraryOwnership(["tt5"], true);
  assert.equal(h.lib.ownsLibraryItem(["tt5"]), true);
});

test("any alias of a title matches its record", () => {
  const h = household({ active: "kid" });
  h.lib.recordLibraryOwnership(["tmdb:movie:5", "tt5"], true);
  assert.equal(h.lib.ownsLibraryItem(["tt5"]), true);
  assert.equal(h.lib.ownsLibraryItem(["tmdb:movie:5"]), true);
});

test("sync merge keeps the later record per title and never loses another device's add", () => {
  const h = household();
  const merged = h.lib.mergeLibOwners(
    { a: { on: true, t: 5 }, b: { on: true, t: 1 } },
    { b: { on: false, t: 9 }, c: { on: true, t: 2 }, junk: "x" },
  );
  assert.deepEqual(merged, {
    a: { on: true, t: 5 },
    b: { on: false, t: 9 },
    c: { on: true, t: 2 },
  });
});

test("the record store is capped by recency", () => {
  const h = household();
  const map: Record<string, { on: boolean; t: number }> = {};
  for (let i = 0; i < 5; i += 1) map[`tt${i}`] = { on: true, t: i };
  assert.deepEqual(Object.keys(h.lib.capLibOwners(map, 2)).sort(), ["tt3", "tt4"]);
});

test("a separate library keeps cloud Continue Watching for the primary only", () => {
  const h = household();
  assert.equal(h.cw.cwProfileScope().private, false, "the primary keeps the cloud");
  h.become("kid");
  assert.equal(h.cw.cwProfileScope().private, true);
  assert.equal(h.cw.cwIsPrivate({ libraryPerProfile: true }, false, false), false, "no sharing");
  assert.equal(h.cw.cwIsPrivate({ cwPerProfile: true }, true, true), true, "old switch unchanged");
});

test("the separation scope names the login's holder and every profile on the login", () => {
  const h = household({ active: "dad" });
  assert.deepEqual(h.cw.separateLibraryScope(), {
    profileId: "dad",
    holderId: "mum",
    sharers: ["mum", "kid"],
  });
});

test("handing the primary role on moves nobody's library or Continue Watching", () => {
  const h = household({ active: "dad" });
  h.cloud.add("tt1");
  h.lib.recordLibraryOwnership(["tt2"], true);
  h.handPrimaryTo("dad");
  assert.equal(h.lib.ownsLibraryItem(["tt1"]), false, "still Mum's");
  assert.equal(h.lib.ownsLibraryItem(["tt2"]), true);
  assert.equal(h.cw.cwProfileScope().private, true, "Dad's progress stays off Mum's cloud");
  h.become("mum");
  assert.equal(h.lib.ownsLibraryItem(["tt1"]), true);
  assert.equal(h.lib.ownsLibraryItem(["tt2"]), false);
  assert.equal(h.cw.cwProfileScope().private, false);
});
