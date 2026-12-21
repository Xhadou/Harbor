import { profileLogin, withoutStremioLogin } from "@/lib/cw-profile";
import type { Combine } from "@/lib/profile-sync/keyed-merge";
import { setItemWithRecovery } from "@/lib/storage-recovery";

/**
 * The watchlist and the installed add-ons of a profile with no Stremio login, as they travel
 * in the sealed library section. With a login both live in the Stremio account, so these
 * stores then read as not there. The TV reads and writes the same shapes (KeyedWrites.kt).
 *
 * Storage only: the modules owning these lists reach the settings module, which this layer
 * must not import (see private-sections.ts). They are told by window event.
 */
export type SyncedTitle = {
  id: string;
  type: "movie" | "series";
  name: string;
  poster?: string;
  imdbId?: string;
  addedAt: number;
};

/** `transportUrl` can hold the user's keys: it travels sealed only and is never logged. */
export type SyncedAddon = { transportUrl: string; id: string; name: string; order: number };

const TITLES = "harbor.watchlist.v1.";
const ADDONS = "harbor.installed-addons.";
/** Set once the user arranged the add-ons; the add-on list shows this order first. */
const ADDON_ORDER = "harbor.addonOrder";

type Raw = Record<string, unknown>;

function readList(key: string): unknown[] | null {
  try {
    const list = JSON.parse(localStorage.getItem(key) ?? "null") as unknown;
    return Array.isArray(list) ? list : null;
  } catch {
    return null;
  }
}

const text = (v: unknown): string => (typeof v === "string" ? v : "");
const time = (v: unknown): number => (typeof v === "number" && Number.isFinite(v) ? v : 0);
const isTt = (v: unknown): v is string => typeof v === "string" && /^tt\d+$/.test(v);

export function keepsTitles(profileId: string): boolean {
  return withoutStremioLogin(profileId);
}

/** Add-ons belong to the login, so they travel with the profile that holds it. */
export function keepsAddons(profileId: string): boolean {
  return withoutStremioLogin(profileId) && profileLogin(profileId)?.holderId === profileId;
}

function toTitle(el: unknown): SyncedTitle | null {
  // The oldest watchlists were a plain list of ids.
  const e = (typeof el === "string" ? { id: el } : el) as Raw | null;
  const id = text(e?.id);
  if (!e || !id) return null;
  const series = e.type === undefined ? /:(tv|series):/.test(id) : e.type === "series";
  const poster = text(e.poster);
  return {
    id,
    type: series ? "series" : "movie",
    name: text(e.name),
    ...(poster && !poster.startsWith("data:") ? { poster } : {}),
    ...(isTt(e.imdbId) ? { imdbId: e.imdbId } : {}),
    addedAt: time(e.addedAt),
  };
}

export function localTitles(profileId: string): Record<string, SyncedTitle> | null {
  const list = readList(TITLES + profileId);
  if (!list) return null;
  const out: Record<string, SyncedTitle> = {};
  for (const el of list) {
    const title = toTitle(el);
    if (title) out[title.id] = title;
  }
  return out;
}

/** What only this device keeps of a title (its episode list, the add-on it came from) stays. */
export function saveTitles(profileId: string, next: Record<string, unknown>): boolean {
  const mine = new Map<string, Raw>();
  for (const el of readList(TITLES + profileId) ?? []) {
    const id = toTitle(el)?.id;
    if (id) mine.set(id, typeof el === "string" ? {} : (el as Raw));
  }
  const ids = [
    ...[...mine.keys()].filter((id) => id in next),
    ...Object.keys(next).filter((id) => !mine.has(id)),
  ];
  const list = ids.map((id) => ({ ...mine.get(id), ...(next[id] as SyncedTitle) }));
  return setItemWithRecovery(TITLES + profileId, JSON.stringify(list));
}

const addonEntries = (profileId: string): Raw[] | null =>
  readList(ADDONS + profileId)?.filter(
    (a): a is Raw => !!a && typeof a === "object" && !!text((a as Raw).transportUrl),
  ) ?? null;

export function localAddons(profileId: string): Record<string, SyncedAddon> | null {
  const list = addonEntries(profileId);
  if (!list) return null;
  const out: Record<string, SyncedAddon> = {};
  list.forEach((a, order) => {
    const transportUrl = text(a.transportUrl);
    const id = text(a.id);
    const name = text(a.name) || text((a.manifest as Raw | undefined)?.name) || id;
    out[transportUrl] = { transportUrl, id, name, order };
  });
  return out;
}

/** When each add-on was put in or moved here. */
export function addonTimes(profileId: string): Record<string, number> {
  const out: Record<string, number> = {};
  for (const a of addonEntries(profileId) ?? []) {
    out[text(a.transportUrl)] = Math.max(time(a.installedAt), time(a.changedAt));
  }
  return out;
}

/** An add-on that arrives has no manifest: the add-on list fetches it when it is first shown. */
export function saveAddons(
  profileId: string,
  next: Record<string, unknown>,
  times: Record<string, number>,
): boolean {
  const mine = new Map((addonEntries(profileId) ?? []).map((a) => [text(a.transportUrl), a]));
  const sorted = (Object.values(next) as SyncedAddon[]).sort(
    (a, b) => a.order - b.order || (a.transportUrl < b.transportUrl ? -1 : 1),
  );
  const list = sorted.map(({ transportUrl, id, name }) => ({
    installedAt: times[transportUrl] ?? 0,
    ...mine.get(transportUrl),
    transportUrl,
    id,
    name,
  }));
  if (!setItemWithRecovery(ADDONS + profileId, JSON.stringify(list))) return false;
  if (profileLogin()?.holderId === profileId) keepShownOrder(list.map((a) => a.transportUrl));
  return true;
}

/** Brings the arranged order in line: the places these add-ons hold in it take their new order. */
function keepShownOrder(urls: string[]): void {
  const shown = (readList(ADDON_ORDER) ?? []).filter((u): u is string => typeof u === "string");
  if (shown.length === 0) return;
  const listed = new Set(urls);
  const rest = urls.slice();
  const next = shown.flatMap((u) => (listed.has(u) ? rest.splice(0, 1) : [u]));
  setItemWithRecovery(ADDON_ORDER, JSON.stringify([...next, ...rest]));
}

export function isTitle(key: string, v: unknown): boolean {
  const t = v as Raw | null;
  return t?.id === key && (t.type === "movie" || t.type === "series");
}

export function isAddon(key: string, v: unknown): boolean {
  const a = v as Raw | null;
  return a?.transportUrl === key && !!text(a.id) && typeof a.order === "number";
}

/** The later copy decides, but what it leaves out or leaves empty is not taken away. */
export const fillFrom: Combine = (mine, theirs) => {
  const given = Object.entries((theirs ?? {}) as Raw).filter(([, v]) => v != null && v !== "");
  return { ...(mine as Raw | undefined), ...Object.fromEntries(given) };
};
