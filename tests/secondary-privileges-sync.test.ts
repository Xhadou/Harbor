// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";

const store = new Map<string, string>();
globalThis.localStorage = {
  getItem: (key: string) => store.get(key) ?? null,
  setItem: (key: string, value: string) => void store.set(key, String(value)),
  removeItem: (key: string) => void store.delete(key),
  clear: () => store.clear(),
  key: (i: number) => [...store.keys()][i] ?? null,
  get length() {
    return store.size;
  },
} as unknown as Storage;

const { DEFAULT } = await import("../src/lib/settings/defaults.ts");
const { getSecondaryPrivileges } = await import("../src/lib/profiles/privileges.ts");
const { registerLayoutSections } = await import("../src/lib/layout-sync/sections.ts");
const { configureLayoutStore } = await import("../src/lib/layout-sync/store.ts");
const { sectionAdapter } = await import("../src/lib/profile-sync/sections.ts");

const off = DEFAULT.secondaryPrivileges;
const granted = { ...off, canAddProfiles: true };

/** The primary grants adding profiles; a second profile has its own settings, granting nothing. */
function household(activeId: "main" | "other") {
  store.clear();
  store.set(
    "harbor.profiles.v1",
    JSON.stringify({
      activeId,
      profiles: [
        { id: "main", name: "Main", isPrimary: true, settingsLinked: false },
        { id: "other", name: "Other", settingsLinked: false },
      ],
    }),
  );
  store.set("harbor.settings.main", JSON.stringify({ ...DEFAULT, secondaryPrivileges: granted }));
  store.set("harbor.settings.other", JSON.stringify({ ...DEFAULT, secondaryPrivileges: off }));
}

test("another profile is allowed what the primary grants, whatever its own copy says", () => {
  household("other");
  const own = { ...DEFAULT, secondaryPrivileges: off };
  assert.equal(getSecondaryPrivileges(own, false).canAddProfiles, true);
});

test("the primary's own settings are read as they are now, not as last saved", () => {
  household("main");
  const live = { ...DEFAULT, secondaryPrivileges: off };
  assert.equal(getSecondaryPrivileges(live, false).canAddProfiles, false);
});

test("the permissions travel with the primary's settings and no other profile's", () => {
  household("main");
  const written: Record<string, unknown>[] = [];
  configureLayoutStore({
    activeProfileId: () => "main",
    isLinked: () => false,
    readActive: () => ({ ...DEFAULT, secondaryPrivileges: granted }),
    writeActive: (patch) => void written.push(patch as Record<string, unknown>),
  });
  registerLayoutSections();
  const settings = sectionAdapter("settings")!;

  const sent = settings.read("main") as Record<string, unknown>;
  assert.deepEqual(sent.secondaryPrivileges, granted);
  settings.write("main", { secondaryPrivileges: off });
  assert.deepEqual(written.at(-1), { secondaryPrivileges: off });

  const theirs = settings.read("other") as Record<string, unknown>;
  assert.equal(Object.hasOwn(theirs, "secondaryPrivileges"), false);
  settings.write("other", { secondaryPrivileges: granted });
  assert.deepEqual(JSON.parse(store.get("harbor.settings.other")!).secondaryPrivileges, off);
  configureLayoutStore(null);
});
