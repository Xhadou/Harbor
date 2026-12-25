// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";
import type {
  LocalProfileLike,
  RosterStore,
  RosterValue,
  SectionAdapter,
} from "../src/lib/profile-sync/types.ts";

type Account = { rev: number; value: RosterValue | null };

/** One device: the real roster section over a storage and a list of profiles of its own. */
function device(profiles: LocalProfileLike[]) {
  const data = new Map<string, string>();
  const storage = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
    key: (i: number) => [...data.keys()][i] ?? null,
    get length() {
      return data.size;
    },
  };
  let adapter: SectionAdapter | null = null;
  const mocks: Record<string, unknown> = {
    "@/lib/storage-recovery": {
      setItemWithRecovery: (k: string, v: string) => (storage.setItem(k, v), true),
    },
    "./sections": {
      registerSection: (_key: string, given: SectionAdapter) => ((adapter = given), true),
    },
  };
  const real = new Map<string, unknown>();
  const require = (name: string): unknown => {
    if (name in mocks) return mocks[name];
    assert.ok(name.startsWith("./"), `Unexpected dependency: ${name}`);
    if (!real.has(name)) {
      const output = ts.transpileModule(
        readFileSync(
          new URL(`../src/lib/profile-sync/${name.slice(2)}.ts`, import.meta.url),
          "utf8",
        ),
        { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
      ).outputText;
      const module = { exports: {} };
      new Function("require", "module", "exports", "localStorage", output)(
        require,
        module,
        module.exports,
        storage,
      );
      real.set(name, module.exports);
    }
    return real.get(name);
  };
  const section =
    require("./roster-section") as typeof import("../src/lib/profile-sync/roster-section.ts");
  const store =
    require("./roster-store") as typeof import("../src/lib/profile-sync/roster-store.ts");
  let list = profiles;
  store.configureRosterStore({
    read: () => list,
    apply: (plan) => void (list = plan.replaceWith),
  } satisfies RosterStore);
  section.registerRosterSection();
  const read = () => adapter!.read("") as RosterValue;
  let rev = 0;
  const take = (account: Account) => {
    if (account.value) adapter!.write("", structuredClone(account.value));
    else section.seedRosterFromLocal();
    rev = account.rev;
  };
  return {
    storage,
    read,
    all: () => list,
    named: (name: string) => list.find((p) => p.name === name),
    edit: (name: string, patch: Partial<LocalProfileLike>) => {
      list = list.map((p) => (p.name === name ? { ...p, ...patch } : p));
    },
    remove: (name: string) => {
      const gone = list.find((p) => p.name === name)!;
      section.noteProfileDeleted(gone.id);
      list = list.filter((p) => p !== gone);
    },
    /** What the engine does with a change: refused at an old revision, taken in, sent again. */
    push: (account: Account) => {
      let value = read();
      if (rev !== account.rev) {
        take(account);
        value = read();
      }
      account.rev += 1;
      account.value = structuredClone(value);
      rev = account.rev;
      adapter!.accepted?.("", value);
    },
    pull: (account: Account) => take(account),
  };
}

function profile(name: string, over: Partial<LocalProfileLike> = {}): LocalProfileLike {
  return {
    id: `p_${name}`,
    name,
    avatar: null,
    color: "#a3e635",
    isPrimary: false,
    kid: null,
    hideContent: null,
    lockedTabs: null,
    settingsLinked: true,
    shareStremioWith: null,
    createdAt: 1,
    ...over,
  };
}

/** Two devices on one account, both holding Mara (primary), Two and Three. */
function household() {
  const account: Account = { rev: 0, value: null };
  const a = device([
    profile("Mara", { isPrimary: true }),
    profile("Two", { avatar: "/avatars/one.webp" }),
    profile("Three"),
  ]);
  a.pull(account);
  a.push(account);
  const b = device([profile("Guest", { isPrimary: true })]);
  b.pull(account);
  assert.deepEqual(
    b.all().map((p) => p.name),
    ["Mara", "Two", "Three"],
  );
  return { account, a, b };
}

test("different profiles changed on two devices both keep their change", () => {
  const { account, a, b } = household();
  a.edit("Two", { name: "Tess" });
  b.edit("Three", { color: "#0a84ff" });
  b.push(account);
  a.push(account);
  b.pull(account);
  for (const d of [a, b]) {
    assert.ok(d.named("Tess"));
    assert.equal(d.named("Three")?.color, "#0a84ff");
  }
});

test("a rename waiting here outlives another device's change to the same profile's colour", () => {
  const { account, a, b } = household();
  a.edit("Two", { name: "Tess" });
  b.edit("Two", { color: "#0a84ff" });
  b.push(account);
  a.pull(account);
  assert.equal(a.named("Tess")?.color, "#0a84ff");
  a.push(account);
  b.pull(account);
  assert.equal(b.named("Tess")?.color, "#0a84ff");
});

test("the same thing changed on both ends the same on both", () => {
  const { account, a, b } = household();
  a.edit("Two", { name: "Tess" });
  b.edit("Two", { name: "Tom" });
  b.push(account);
  a.push(account);
  b.pull(account);
  assert.deepEqual(
    a.all().map((p) => p.name),
    b.all().map((p) => p.name),
  );
  assert.ok(a.named("Tom"));
});

test("a change that was sent does not come back over a later one from elsewhere", () => {
  const { account, a, b } = household();
  a.edit("Two", { name: "Tess" });
  a.push(account);
  b.pull(account);
  b.edit("Tess", { name: "Tom" });
  b.push(account);
  a.pull(account);
  assert.ok(a.named("Tom"));
});

test("a picture taken off is taken off on the other device and stays off", () => {
  const { account, a, b } = household();
  a.edit("Two", { avatar: null });
  a.push(account);
  b.pull(account);
  assert.equal(b.named("Two")?.avatar, null);
  b.push(account);
  a.pull(account);
  assert.equal(a.named("Two")?.avatar, null);
});

test("a photo of this device's own, which never travels, is kept", () => {
  const { account, a, b } = household();
  b.edit("Three", { avatar: "data:image/png;base64,AAAA" });
  b.push(account);
  a.edit("Three", { color: "#0a84ff" });
  a.push(account);
  b.pull(account);
  assert.equal(b.named("Three")?.avatar, "data:image/png;base64,AAAA");
  assert.equal(b.named("Three")?.color, "#0a84ff");
});

test("a photo of one device's own leaves the catalogue picture on the others", () => {
  const { account, a, b } = household();
  const photo = "data:image/png;base64,AAAA";
  a.edit("Two", { avatar: photo });
  a.push(account);
  b.pull(account);
  assert.equal(b.named("Two")?.avatar, "/avatars/one.webp");
  b.edit("Two", { color: "#0a84ff" });
  b.push(account);
  a.pull(account);
  assert.equal(a.named("Two")?.avatar, photo, "nobody chose another picture");
  a.push(account);
  b.pull(account);
  assert.equal(b.named("Two")?.avatar, "/avatars/one.webp");
  b.edit("Two", { avatar: "/avatars/two.webp" });
  b.push(account);
  a.pull(account);
  assert.equal(a.named("Two")?.avatar, "/avatars/two.webp");
  a.edit("Two", { avatar: photo });
  a.push(account);
  a.edit("Two", { avatar: null });
  a.push(account);
  b.pull(account);
  assert.equal(b.named("Two")?.avatar, null);
});

test("a profile deleted here stays deleted when another device was first", () => {
  const { account, a, b } = household();
  a.remove("Three");
  b.edit("Two", { name: "Tess" });
  b.push(account);
  a.push(account);
  b.pull(account);
  for (const d of [a, b])
    assert.deepEqual(
      d.all().map((p) => p.name),
      ["Mara", "Tess"],
    );
});

test("a profile deleted elsewhere goes, even with a change waiting here", () => {
  const { account, a, b } = household();
  b.remove("Three");
  b.push(account);
  a.edit("Three", { name: "Theo" });
  a.push(account);
  assert.deepEqual(
    a.all().map((p) => p.name),
    ["Mara", "Two"],
  );
});

test("two devices choosing a primary leave exactly one", () => {
  const { account, a, b } = household();
  a.edit("Mara", { isPrimary: false });
  a.edit("Two", { isPrimary: true });
  b.edit("Mara", { isPrimary: false });
  b.edit("Three", { isPrimary: true });
  b.push(account);
  a.push(account);
  b.pull(account);
  for (const d of [a, b]) {
    assert.deepEqual(
      d
        .all()
        .filter((p) => p.isPrimary)
        .map((p) => p.name),
      ["Three"],
    );
  }
});

test("a primary chosen here holds beside another device's rename", () => {
  const { account, a, b } = household();
  a.edit("Mara", { isPrimary: false });
  a.edit("Two", { isPrimary: true });
  b.edit("Three", { name: "Theo" });
  b.push(account);
  a.push(account);
  b.pull(account);
  for (const d of [a, b]) {
    assert.deepEqual(
      d
        .all()
        .filter((p) => p.isPrimary)
        .map((p) => p.name),
      ["Two"],
    );
    assert.ok(d.named("Theo"));
  }
});

test("a device updated from an earlier version keeps the change it had not sent", () => {
  const { account, a, b } = household();
  a.storage.removeItem("harbor.sync.roster.agreed");
  a.edit("Two", { name: "Tess" });
  b.edit("Three", { color: "#0a84ff" });
  b.push(account);
  a.pull(account);
  assert.ok(a.named("Tess"));
  assert.equal(a.named("Three")?.color, "#0a84ff");
});

test("a picture chosen before the update and never sent is not read as taken off", () => {
  const { account, a, b } = household();
  a.edit("Three", { avatar: "/avatars/two.webp" });
  a.read();
  a.storage.removeItem("harbor.sync.roster.agreed");
  b.edit("Two", { name: "Tess" });
  b.push(account);
  a.pull(account);
  assert.equal(a.named("Three")?.avatar, "/avatars/two.webp");
  a.push(account);
  b.pull(account);
  assert.equal(b.named("Three")?.avatar, "/avatars/two.webp");
});

test("limits whose keys come in another order are not a change", () => {
  const { account, a, b } = household();
  a.edit("Two", { lockedTabs: { live: true, search: true } });
  a.push(account);
  b.pull(account);
  b.edit("Two", { lockedTabs: { search: true, live: true } });
  a.edit("Two", { lockedTabs: { live: false, search: true } });
  b.edit("Three", { color: "#0a84ff" });
  b.push(account);
  a.push(account);
  b.pull(account);
  for (const d of [a, b]) {
    assert.deepEqual(d.named("Two")?.lockedTabs, { live: false, search: true });
    assert.equal(d.named("Three")?.color, "#0a84ff");
  }
});
