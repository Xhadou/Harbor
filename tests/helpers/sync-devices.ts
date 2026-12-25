// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { registerHooks } from "node:module";
import { passThrough } from "../_module-hooks.ts";
import type {
  LocalProfileLike,
  PushWrite,
  RosterApply,
  SyncDoc,
} from "../../src/lib/profile-sync/types.ts";
import type { BackupSectionKey } from "../../src/lib/backup.ts";
import type { Settings } from "../../src/lib/settings/types.ts";

/**
 * Two devices and one account: the real engine, roster, settings sections and stored settings
 * over a storage per device. The providers' part is done in their order: what a pull brings is
 * in the refs at once, and stored and switched to only once it is over.
 */
type Service = {
  docs: Map<string, SyncDoc>;
  newestFirst: boolean;
  /** A pull can't reach it; a push still does. */
  offline: boolean;
  pulls: number;
  state: () => SyncDoc[];
  push: (writes: PushWrite[]) => unknown[];
};

let clock = 0;
const service: Service = {
  docs: new Map(),
  newestFirst: false,
  offline: false,
  pulls: 0,
  state: () => {
    service.pulls += 1;
    if (service.offline) throw new Error("offline");
    const docs = [...service.docs.values()].sort((a, b) => a.at.localeCompare(b.at));
    return structuredClone(service.newestFirst ? docs.reverse() : docs);
  },
  push: (writes) => {
    const at = new Date(1_800_000_000_000 + ++clock * 1000).toISOString();
    return writes.map((w) => {
      const held = service.docs.get(w.key);
      if ((held?.rev ?? 0) !== w.baseRev)
        return { key: w.key, ok: false, current: structuredClone(held) };
      const rev = w.baseRev + 1;
      const value = JSON.parse(JSON.stringify("value" in w ? w.value : null));
      service.docs.set(w.key, { key: w.key, rev, at, value });
      return { key: w.key, ok: true, rev };
    });
  },
};

const CLIENT = `
const s = globalThis.__service;
export const syncArm = () => "ok";
export const httpStatusOf = () => 0;
export const isAuthFailure = () => false;
export const isRateLimited = () => false;
export const isRejection = () => false;
export const rejectedKeyOf = () => "";
export const resultKey = (r) => r.key;
export const fetchSyncState = async () => ({ rev: 0, serverTime: "", docs: s.state() });
export const pushSyncWrites = async (writes) => ({ serverTime: "", results: s.push(writes) });
`;

let data = new Map<string, string>();
Object.assign(globalThis, {
  __service: service,
  localStorage: {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
    key: (i: number) => [...data.keys()][i] ?? null,
    get length() {
      return data.size;
    },
  },
  window: Object.assign(new EventTarget(), { setTimeout, clearTimeout }),
});

const at = (path: string) => new URL(`../../src/lib/${path}`, import.meta.url).href;
registerHooks({
  load(url: string, context: unknown, nextLoad: Parameters<typeof passThrough>[2]) {
    if (url === at("profile-sync/client.ts"))
      return { format: "module", shortCircuit: true, source: CLIENT };
    if (url !== at("config/endpoints.ts") && url !== at("theme-auth.ts"))
      return passThrough(url, context, nextLoad);
    const signedIn =
      url === at("theme-auth.ts") ? "session = { user: { id: 'acct' } } as never;" : "";
    const source = `import.meta.env = {} as never;\n${readFileSync(new URL(url), "utf8")}\n${signedIn}`;
    return { format: "module-typescript", shortCircuit: true, source };
  },
});

const { runPull, runPush } = await import("../../src/lib/profile-sync/engine.ts");
const { markHydrated, resetHydration } = await import("../../src/lib/profile-sync/revs.ts");
const { dropFromQueue, queueSize } = await import("../../src/lib/profile-sync/queue.ts");
const { knownSyncIds, syncIdFor } = await import("../../src/lib/profile-sync/id-map.ts");
const { markSectionDirty } = await import("../../src/lib/profile-sync/scheduler.ts");
const { configureRosterStore } = await import("../../src/lib/profile-sync/roster-store.ts");
const { registerRosterSection } = await import("../../src/lib/profile-sync/roster-section.ts");
const { configureLayoutStore, liveLayoutStore } =
  await import("../../src/lib/layout-sync/store.ts");
const { markSettingsChanged, registerLayoutSections } =
  await import("../../src/lib/layout-sync/sections.ts");
const { markLinkChanged } = await import("../../src/lib/layout-sync/link-change.ts");
const { queueRestoredSettings } = await import("../../src/lib/layout-sync/restored-settings.ts");
const { applyBackup, buildBackup, parseBackup } = await import("../../src/lib/backup.ts");
const { registerSection } = await import("../../src/lib/profile-sync/sections.ts");
const { DEFAULT } = await import("../../src/lib/settings/defaults.ts");
const stored = await import("../../src/lib/settings/profile-store.ts");

registerRosterSection();
registerLayoutSections();
// Sealed sections open and close on their own time and have tests of their own.
for (const key of ["vault", "vaultkeys", "vaultlink", "devices"])
  registerSection(key, { read: () => null, write: () => true });

export { DEFAULT };

export function profile(name: string, over: Partial<LocalProfileLike> = {}): LocalProfileLike {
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

const SECTIONS = ["home", "anime", "nav", "services", "settings"];
const shares = (p?: LocalProfileLike) => p?.settingsLinked !== false;

export class Device {
  data = new Map<string, string>();
  profiles: LocalProfileLike[];
  activeId: string;
  source: { profileId: string; linked: boolean };
  live: Settings;
  /** SettingsProvider is not up yet. */
  loading = false;
  /** What it may send: the real gate is one per app, and here two devices share it. */
  private pulled: string[] = [];

  constructor(profiles: LocalProfileLike[], active = profiles[0].name) {
    this.profiles = profiles;
    this.activeId = this.id(active);
    this.source = { profileId: this.activeId, linked: shares(this.named(active)) };
    this.live = { ...DEFAULT };
    this.on();
    for (const p of profiles) stored.storeBlobFor(this.live, p.id, shares(p));
    this.render();
  }

  named(name: string) {
    return this.profiles.find((p) => p.name === name);
  }
  id(name: string) {
    return this.named(name)!.id;
  }

  /** The modules have one state: it is this device's from here on. */
  on() {
    if (data !== this.data) {
      resetHydration();
      for (const key of this.pulled) markHydrated(key);
    }
    data = this.data;
    configureRosterStore({
      read: () => this.profiles,
      apply: (plan: RosterApply) => this.adopt(plan.replaceWith),
    });
    const settings = liveLayoutStore({
      source: () => this.source,
      switchTo: (id, linked) => this.switchTo(id, linked),
      read: () => this.live,
      write: (patch) => void (this.live = { ...this.live, ...patch }),
    });
    configureLayoutStore(this.loading ? null : settings);
    return this;
  }

  /** profiles.tsx, taking in a roster. */
  private adopt(next: LocalProfileLike[]) {
    stored.forkNewlyOwn(this.profiles, next);
    this.profiles = next;
  }

  /** settings.tsx switchProfile. */
  private switchTo(profileId: string, linked: boolean) {
    const cur = this.source;
    if (cur.profileId === profileId && cur.linked === linked) return;
    const same =
      stored.sourceKeyFor(cur.profileId, cur.linked) === stored.sourceKeyFor(profileId, linked);
    if (!same) stored.persistEffective(this.live, cur.profileId, cur.linked);
    this.source = { profileId, linked };
    if (same) return;
    this.live = stored.loadEffective(profileId, linked);
    stored.persistEffective(this.live, profileId, linked);
  }

  /** What React does once it gets to it: store both, then settings-profile-bridge.tsx. */
  render() {
    const saved = { profiles: this.profiles, activeId: this.activeId };
    this.data.set("harbor.profiles.v1", JSON.stringify(saved));
    stored.persistEffective(this.live, this.source.profileId, this.source.linked);
    this.switchTo(this.activeId, shares(this.profiles.find((p) => p.id === this.activeId)));
  }

  use(name: string) {
    this.on();
    this.activeId = this.id(name);
    this.render();
    return this;
  }

  /** settings.tsx update(). */
  set(patch: Partial<Settings>) {
    this.on();
    this.live = { ...this.live, ...patch };
    markSettingsChanged(this.source.profileId, patch);
    this.render();
    return this;
  }

  /** settings-scope-card.tsx: "Settings for this profile", for the one on screen. */
  share(linked: boolean) {
    this.on();
    if (!linked) stored.forkToProfile(this.activeId);
    this.switchTo(this.activeId, linked);
    this.edit(this.activeId, { settingsLinked: linked });
    return this;
  }

  /** profiles.tsx updateProfile. */
  edit(id: string, patch: Partial<LocalProfileLike>) {
    this.on();
    this.profiles = this.profiles.map((p) => (p.id === id ? { ...p, ...patch } : p));
    if (patch.settingsLinked !== undefined) markLinkChanged(id);
    markSectionDirty("profiles");
    this.render();
    return this;
  }

  /** backup-row.tsx: the file "Export your setup" writes, with these parts of it. */
  async backup(parts: BackupSectionKey[]) {
    this.on().render();
    return JSON.stringify(await buildBackup(parts));
  }

  /** "Restore from a backup": the page is loaded again, and sends what waits as it goes. */
  async restore(file: string, online = true) {
    this.on();
    const parsed = parseBackup(file);
    assert.ok(parsed.ok);
    await applyBackup(parsed.backup);
    if (online) await runPush();
    resetHydration();
    this.pulled = [];
    configureRosterStore(null);
    queueRestoredSettings();
    const saved = JSON.parse(this.data.get("harbor.profiles.v1")!);
    this.profiles = saved.profiles;
    this.activeId = saved.activeId;
    const linked = shares(this.profiles.find((p) => p.id === this.activeId));
    this.source = { profileId: this.activeId, linked };
    this.live = stored.loadEffective(this.activeId, linked);
    return this.on();
  }

  /** How many documents wait to be sent. */
  waiting() {
    this.on();
    return queueSize();
  }

  /** Takes one document out of what waits to be sent. */
  drop(key: string) {
    this.on();
    dropFromQueue(key);
  }

  async pull() {
    this.on();
    assert.ok((await runPull()).ok);
    this.pulled = knownSyncIds().flatMap((id) => SECTIONS.map((s) => `${id}:${s}`));
    this.pulled.push("account:profiles");
    this.render();
  }

  async sync() {
    await this.pull();
    await this.push();
  }

  async push() {
    this.on();
    for (let i = 0; i < 4 && queueSize() > 0; i += 1) await runPush();
    this.render();
  }

  /** One push, and what came of it. */
  async pushOnce() {
    this.on();
    const outcome = await runPush();
    this.render();
    return outcome;
  }

  /** The settings `name` has on this device. */
  settings(name: string): Settings {
    this.use(name);
    return this.live;
  }

  key(name: string, section = "settings") {
    const current = data;
    data = this.data;
    const syncId = syncIdFor(this.id(name));
    data = current;
    return `${syncId}:${section}`;
  }
}

export { service };

/** What the account holds of a profile. */
export function held(on: Device, name: string, section = "settings"): Record<string, unknown> {
  return service.docs.get(on.key(name, section))?.value as Record<string, unknown>;
}

/** Another app writes one document, as 1.0.54 and the TV app do: that profile's and no other's. */
export function writeAlone(on: Device, name: string, value: unknown, section = "settings"): void {
  const key = on.key(name, section);
  const [answer] = service.push([{ key, baseRev: service.docs.get(key)?.rev ?? 0, value }]);
  assert.ok((answer as { ok: boolean }).ok);
}

export function newAccount(newestFirst: boolean): void {
  service.docs.clear();
  service.newestFirst = newestFirst;
  service.offline = false;
}
