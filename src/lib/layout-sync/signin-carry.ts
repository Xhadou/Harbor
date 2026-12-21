import type { InstalledAddon } from "@/lib/addon-store";
import { moveDeviceAddonsToAccount } from "@/lib/addons-store/move-to-account";
import { keepsProgressApart, profileLogin, separateLibraryScope } from "@/lib/cw-profile";
import { progressToShare, shareProgress } from "@/lib/login-handover";
import { recordLibraryOwnership } from "@/lib/profile-library";
import { readLocalRoster } from "@/lib/profile-sync/roster-store";
import { getSyncStatus, subscribeSyncStatus } from "@/lib/profile-sync/status";
import { secretsUnreadable } from "@/lib/secret-store";
import { joinLoginProgress } from "@/lib/signed-out-progress";
import {
  ANIME_CLOUD_ID,
  cloudWriteId,
  invalidateLibraryCache,
  library,
  saveStremioBookmark,
} from "@/lib/stremio";
import { watchlistImdbId } from "@/lib/watchlist-cloud-id";
import {
  goneFromList,
  letGoOf,
  PRIVATE_LIBRARY_SYNCED,
  sealedSignedOutLists,
  type SignedOutList,
} from "./private-sections";
import {
  addonTimes,
  localAddons,
  localTitles,
  type SyncedAddon,
  type SyncedTitle,
} from "./signed-out-stores";
import { accountStremioKey } from "./vault-section";

/**
 * What a profile kept without a Stremio login goes into the account once it signs in, on
 * whichever device that happens.
 *
 * The account's own lists decide, not the moment: while a login is there and the sealed
 * library still lists titles or add-ons, they are added to Stremio where it does not have
 * them, and only those it then holds are taken off the list. So a failure is simply tried
 * again, two devices doing it at once do no harm, and a title later removed from Stremio
 * does not come back from here. Nothing already in the account is written over.
 *
 * Progress has no such list (its stores go on being used), so it is sent at the sign-in
 * alone, and never over a later place in the cloud.
 */
const MARKS_KEY = "harbor.signedout.v1";
const DELAY_MS = 2_000;

/** A profile seen without a login; `in` once it signed in, until everything is over. */
type Mark = { in?: number; progress?: boolean };

function readMarks(): Record<string, Mark> {
  try {
    const raw = JSON.parse(localStorage.getItem(MARKS_KEY) ?? "null") as unknown;
    return raw && typeof raw === "object" ? (raw as Record<string, Mark>) : {};
  } catch {
    return {};
  }
}

function writeMarks(marks: Record<string, Mark>): void {
  try {
    localStorage.setItem(MARKS_KEY, JSON.stringify(marks));
  } catch {
    /* what is sealed is still carried; only what never got that far waits */
  }
}

/** Notices which profiles are without a login, and which of them just got one. */
export function noteLogins(): void {
  const roster = readLocalRoster();
  // Before the profiles are up the roster is empty, which must not forget who is waiting.
  if (secretsUnreadable() || roster.length === 0) return;
  const marks = readMarks();
  const next: Record<string, Mark> = {};
  const signedIn: string[] = [];
  for (const { id } of roster) {
    const mark = marks[id];
    const login = profileLogin(id);
    if (login && !login.authKey) next[id] = {};
    else if (!mark) continue;
    else if (!login || mark.in) next[id] = mark;
    else {
      next[id] = { in: Date.now() };
      signedIn.push(id);
    }
  }
  if (JSON.stringify(next) !== JSON.stringify(marks)) writeMarks(next);
  for (const id of signedIn) joinLoginProgress(id);
}

type Listed<T> = Map<string, { t: number; v: T }>;

/** What the account lists, and at a sign-in also what this device never got to seal. */
async function listed<T>(
  list: SignedOutList,
  profileId: string,
  local: Record<string, T> | null,
  timeOf: (key: string, v: T) => number,
  until: number,
): Promise<Listed<T>> {
  const out: Listed<T> = new Map();
  for (const [key, e] of Object.entries((await sealedSignedOutLists(profileId))[list])) {
    out.set(key, { t: e.t, v: e.v as T });
  }
  for (const [key, v] of Object.entries(local ?? {})) {
    const t = timeOf(key, v);
    if (out.has(key) || t > until || goneFromList(list, profileId, key) >= t) continue;
    out.set(key, { t, v });
  }
  return out;
}

type Login = { profileId: string; holderId: string; authKey: string };

const stillOn = (login: Login): boolean => {
  const now = profileLogin(login.profileId);
  return now?.authKey === login.authKey && now.holderId === login.holderId;
};

const isHeld = (item: { removed?: boolean; temp?: boolean }) => !item.removed && !item.temp;

/** Whether nothing is left to try again. */
async function carryTitles(login: Login, signedInAt?: number): Promise<boolean> {
  const { profileId, holderId, authKey } = login;
  const own = signedInAt && (profileId === holderId || separateLibraryScope(profileId));
  const titles = await listed<SyncedTitle>(
    "titles",
    profileId,
    own ? localTitles(profileId) : null,
    (_id, v) => v.addedAt,
    signedInAt ?? 0,
  );
  const send: Array<{ id: string; writeId: string; t: number; v: SyncedTitle }> = [];
  for (const [id, { t, v }] of titles) {
    // Stremio's library has no place for anime ids: they stay on the profile's own list.
    if (ANIME_CLOUD_ID.test(id)) continue;
    const imdbId = v.imdbId ?? (await watchlistImdbId(id));
    const writeId = cloudWriteId(id, imdbId, !!imdbId);
    if (writeId) send.push({ id, writeId, t, v });
  }
  if (send.length === 0) return true;
  const cloud = new Set((await library(authKey)).filter(isHeld).map((item) => item._id));
  const landed = new Map<string, number>();
  for (const { id, writeId, t, v } of send) {
    if (!stillOn(login)) return false;
    const inCloud = cloud.has(writeId) || cloud.has(id);
    recordLibraryOwnership([id, v.imdbId, writeId], true, { ownerId: profileId, inCloud });
    if (!inCloud) {
      try {
        await saveStremioBookmark(authKey, writeId, v, true);
      } catch {
        continue;
      }
      cloud.add(writeId);
    }
    landed.set(id, t);
  }
  if (!stillOn(login)) return false;
  letGoOf("titles", profileId, landed);
  if (landed.size > 0) {
    invalidateLibraryCache();
    window.dispatchEvent(new CustomEvent(PRIVATE_LIBRARY_SYNCED));
  }
  return landed.size === send.length;
}

async function carryAddons(login: Login, signedInAt?: number): Promise<boolean> {
  const { profileId, authKey } = login;
  const times = signedInAt ? addonTimes(profileId) : {};
  const addons = await listed<SyncedAddon>(
    "addons",
    profileId,
    signedInAt ? localAddons(profileId) : null,
    (url) => times[url] ?? 0,
    signedInAt ?? 0,
  );
  if (addons.size === 0) return true;
  const device: InstalledAddon[] = [...addons.values()]
    .sort((a, b) => a.v.order - b.v.order)
    .map(({ v }) => ({ id: v.id, transportUrl: v.transportUrl, installedAt: 0 }));
  const result = await moveDeviceAddonsToAccount(authKey, device);
  if (!result.ok || !stillOn(login)) return false;
  letGoOf("addons", profileId, new Map(result.held.map((url) => [url, addons.get(url)!.t])));
  if (result.moved > 0) window.dispatchEvent(new CustomEvent("harbor:addons-changed"));
  return result.held.length === device.length;
}

async function carryProgress(login: Login, signedInAt: number): Promise<boolean> {
  if (keepsProgressApart(login.profileId)) return true;
  const kept = progressToShare(login.profileId).filter((e) => e.t <= signedInAt);
  if (kept.length === 0) return true;
  const read = await shareProgress(login.authKey, kept, true);
  invalidateLibraryCache();
  window.dispatchEvent(new CustomEvent("harbor:continue-watching-updated"));
  return read;
}

const attempt = (work: Promise<boolean>): Promise<boolean> => work.catch(() => false);

/** One pass over every profile whose login is signed in. */
export async function carryIntoStremio(): Promise<void> {
  if (secretsUnreadable()) return;
  const logins = readLocalRoster()
    .map((p) => profileLogin(p.id))
    .filter((login): login is Login => !!login?.authKey)
    // The holder first: a title it shares with another profile is then its own already.
    .sort((a, b) => Number(b.profileId === b.holderId) - Number(a.profileId === a.holderId));
  for (const login of logins) {
    const id = login.profileId;
    const at = readMarks()[id]?.in;
    // Signing out on one device leaves the others signed in, but takes the login off the
    // account. What is listed then is what the profile goes on with, not left over.
    if (!at && (await accountStremioKey(login.holderId)) !== login.authKey) continue;
    let done = await attempt(carryTitles(login, at));
    if (id === login.holderId) done = (await attempt(carryAddons(login, at))) && done;
    if (!at) continue;
    const progress =
      readMarks()[id]?.progress || (stillOn(login) && (await attempt(carryProgress(login, at))));
    const marks = readMarks();
    // Signed out meanwhile, or in again: that sign-in has its own pass.
    if (marks[id]?.in !== at) continue;
    if (done && progress) delete marks[id];
    else marks[id] = { in: at, ...(progress ? { progress } : {}) };
    writeMarks(marks);
  }
}

/** Looks after every sign-in, after a pull, and when the network is back. Returns a stop. */
export function startSigninCarry(): () => void {
  let timer: ReturnType<typeof setTimeout> | null = null;
  let running = false;
  let again = false;
  const run = async () => {
    timer = null;
    if (running) {
      again = true;
      return;
    }
    running = true;
    await carryIntoStremio().catch(() => {});
    running = false;
    if (again) {
      again = false;
      soon();
    }
  };
  const soon = () => {
    if (timer) clearTimeout(timer);
    timer = setTimeout(() => void run(), DELAY_MS);
  };
  const onLogin = () => {
    noteLogins();
    soon();
  };
  const logins = [
    "harbor:stremio-session-changed",
    "harbor:stremio-session-adopted",
    "harbor:profiles-updated",
  ];
  const others = ["online", PRIVATE_LIBRARY_SYNCED];
  for (const name of logins) window.addEventListener(name, onLogin);
  for (const name of others) window.addEventListener(name, soon);
  let lastPullAt = getSyncStatus().lastPullAt;
  const offStatus = subscribeSyncStatus(() => {
    const at = getSyncStatus().lastPullAt;
    if (at === lastPullAt) return;
    lastPullAt = at;
    soon();
  });
  onLogin();
  return () => {
    if (timer) clearTimeout(timer);
    offStatus();
    for (const name of logins) window.removeEventListener(name, onLogin);
    for (const name of others) window.removeEventListener(name, soon);
  };
}
