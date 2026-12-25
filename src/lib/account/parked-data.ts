import { getUiLanguage, getUiRegion } from "@/lib/i18n/store";
import { flushSecrets, getAllSecrets, secretsSaved, setSecret } from "@/lib/secret-store";
import { writeSettingsFile } from "@/lib/settings/file-store";
import { MIRROR_KEY, SHARED_KEY } from "@/lib/settings/profile-store";
import { isPrunable, setItemWithRecovery } from "@/lib/storage-recovery";
import { SESSION_KEY } from "@/lib/theme-auth";
import {
  PARKED_SECRETS_PREFIX,
  accountsDeletedInSwiftEdition,
  deviceOwner,
  eraseWithAccount,
  finishOwnerChange,
  forgetDeletedInSwiftEdition,
  notePutAway,
  ownerChange,
  takeArrival,
  writeOwnerChange,
} from "./device-owner";

/**
 * Changing hands. When an account signs in on a device that holds another account's things,
 * those are put away under their owner before the app starts, and the newcomer's own come out
 * if they were here before. Nothing is lost, unsent changes included, and neither account can
 * see the other's. Deleting an account clears its things by the same road.
 *
 * It runs at launch, before anything is drawn, because by then nothing holds a copy in memory
 * that it could write back afterwards.
 */
/** What belongs to this installation or to the change itself, whoever is signed in. */
const DEVICE_KEYS = new Set([
  "harbor.together.clientId",
  "harbor.removed-features.purged.v1",
  "harbor.deeplink.launchseen.v1",
]);
const DEVICE_PREFIXES = [
  "harbor.account.",
  "harbor.update.",
  "harbor.theme-session",
  // Each account's own already, and forgotten when it signs out.
  "harbor.vault-key.",
  "harbor.vault-password.",
  "harbor.device-session.",
  PARKED_SECRETS_PREFIX,
];

/** The databases that hold what a person added; every other one is a cache. */
const PERSONAL_DATABASES = ["harbor-custom-artwork", "harbor-local-library", "harbor-avatar-packs"];

const DATABASE = "harbor-parked";
const STORE = "accounts";
const ARRIVED_KEY = "harbor.account.arrived";
const FAILED_KEY = "harbor.account.change-failed";

type Rows = Record<string, Array<[IDBValidKey, unknown]>>;
type Parked = { local: Record<string, string>; databases: Record<string, Rows> };

export function staysWithDevice(key: string): boolean {
  return DEVICE_KEYS.has(key) || DEVICE_PREFIXES.some((prefix) => key.startsWith(prefix));
}

function done<T>(request: IDBRequest<T>): Promise<T> {
  return new Promise((resolve, reject) => {
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}

function finished(transaction: IDBTransaction): Promise<void> {
  return new Promise((resolve, reject) => {
    transaction.oncomplete = () => resolve();
    transaction.onerror = transaction.onabort = () => reject(transaction.error);
  });
}

/** Every personal database has the same shape: one version, and stores with keys of their own. */
function open(name: string, stores: string[]): Promise<IDBDatabase> {
  const request = indexedDB.open(name, 1);
  request.onupgradeneeded = () => {
    for (const store of stores) request.result.createObjectStore(store);
  };
  return done(request);
}

async function readDatabase(name: string): Promise<Rows> {
  const known = await indexedDB.databases();
  if (!known.some((db) => db.name === name)) return {};
  const db = await open(name, []);
  try {
    const rows: Rows = {};
    for (const store of db.objectStoreNames) {
      const source = db.transaction(store, "readonly").objectStore(store);
      const [keys, values] = await Promise.all([done(source.getAllKeys()), done(source.getAll())]);
      rows[store] = keys.map((key, i) => [key, values[i]]);
    }
    return rows;
  } finally {
    db.close();
  }
}

async function clearDatabase(name: string): Promise<void> {
  const known = await indexedDB.databases();
  if (!known.some((db) => db.name === name)) return;
  const db = await open(name, []);
  try {
    for (const store of db.objectStoreNames) {
      const transaction = db.transaction(store, "readwrite");
      transaction.objectStore(store).clear();
      await finished(transaction);
    }
  } finally {
    db.close();
  }
}

async function fillDatabase(name: string, rows: Rows): Promise<void> {
  const stores = Object.keys(rows);
  if (stores.length === 0) return;
  const db = await open(name, stores);
  try {
    for (const store of stores) {
      const transaction = db.transaction(store, "readwrite");
      const target = transaction.objectStore(store);
      for (const [key, value] of rows[store]) target.put(value, key);
      await finished(transaction);
    }
  } finally {
    db.close();
  }
}

async function onParked<T>(
  mode: IDBTransactionMode,
  work: (store: IDBObjectStore) => IDBRequest<T>,
): Promise<T> {
  const db = await open(DATABASE, [STORE]);
  try {
    const transaction = db.transaction(STORE, mode);
    const request = work(transaction.objectStore(STORE));
    await finished(transaction);
    return request.result;
  } finally {
    db.close();
  }
}

/** `localStorage` lists only what it holds itself: the secret store's keys are not among them. */
function personalKeys(): string[] {
  const keys: string[] = [];
  for (let i = 0; i < localStorage.length; i += 1) {
    const key = localStorage.key(i);
    if (key && !staysWithDevice(key)) keys.push(key);
  }
  return keys;
}

function personalSecrets(): [string, string][] {
  return Object.entries(getAllSecrets()).filter(([key]) => !staysWithDevice(key));
}

async function park(owner: string): Promise<void> {
  const parked: Parked = { local: {}, databases: {} };
  for (const key of personalKeys()) {
    const value = localStorage.getItem(key);
    if (value !== null && !isPrunable(key)) parked.local[key] = value;
  }
  for (const name of PERSONAL_DATABASES) parked.databases[name] = await readDatabase(name);
  await onParked("readwrite", (store) => store.put(parked, owner));
  setSecret(PARKED_SECRETS_PREFIX + owner, JSON.stringify(Object.fromEntries(personalSecrets())));
  await flushSecrets();
  if (!secretsSaved()) throw new Error("The sign-ins could not be put away.");
  notePutAway(owner, true);
}

async function clear(): Promise<void> {
  for (const key of personalKeys()) localStorage.removeItem(key);
  for (const [key] of personalSecrets()) setSecret(key, null);
  for (const name of PERSONAL_DATABASES) await clearDatabase(name);
  sessionStorage.clear();
}

async function bringBack(owner: string): Promise<boolean> {
  const parked = (await onParked("readonly", (store) => store.get(owner))) as Parked | undefined;
  if (!parked) return false;
  for (const [key, value] of Object.entries(parked.local)) setItemWithRecovery(key, value);
  for (const [name, rows] of Object.entries(parked.databases)) await fillDatabase(name, rows);
  const secrets = getAllSecrets()[PARKED_SECRETS_PREFIX + owner];
  for (const [key, value] of Object.entries(
    JSON.parse(secrets ?? "{}") as Record<string, string>,
  )) {
    setSecret(key, value);
  }
  return true;
}

async function dropParked(owner: string): Promise<void> {
  await onParked("readwrite", (store) => store.delete(owner));
  setSecret(PARKED_SECRETS_PREFIX + owner, null);
}

/** An account that is new here starts in the language the person before it was reading. */
function keepLanguage(uiLanguage: string, region: string | undefined): void {
  const seed = JSON.stringify({ uiLanguage, region });
  localStorage.setItem(SHARED_KEY, seed);
  localStorage.setItem(MIRROR_KEY, seed);
}

/** Deleted in the Swift edition: what is put away of it goes now, and what is in place by the change. */
async function clearDeletedAccounts(): Promise<void> {
  const gone = accountsDeletedInSwiftEdition();
  if (gone.length === 0) return;
  for (const id of gone) {
    if (ownerChange() ? ownerChange()?.from === id : deviceOwner() === id) eraseWithAccount(id);
    if (sessionOf(localStorage.getItem(SESSION_KEY)) === id) localStorage.removeItem(SESSION_KEY);
    for (const key of Object.keys(getAllSecrets())) {
      if (key.startsWith("harbor.vault-") && key.endsWith(`.${id}`)) setSecret(key, null);
    }
    await dropParked(id);
    notePutAway(id, false);
  }
  forgetDeletedInSwiftEdition();
  await flushSecrets();
}

function sessionOf(raw: string | null): string | undefined {
  try {
    return (JSON.parse(raw ?? "null") as { user?: { id?: string } } | null)?.user?.id;
  } catch {
    return undefined;
  }
}

/**
 * Carries out the change of owner that a sign-in or a deletion asked for. Returns whether the
 * page has to load again: what was read while it started belongs to the account that left.
 */
export async function settleOwnerChange(): Promise<boolean> {
  await clearDeletedAccounts();
  const change = ownerChange();
  if (!change) return false;
  const { from, to } = change;
  const [language, region] = [getUiLanguage(), getUiRegion()];
  if (!change.stage) {
    try {
      await park(from);
    } catch {
      // Still all here and untouched, so nobody is let in over it.
      takeArrival();
      writeOwnerChange(null);
      sessionStorage.setItem(FAILED_KEY, "1");
      return false;
    }
    writeOwnerChange({ ...change, stage: "parked" });
  }
  if (change.stage !== "cleared") {
    await clear();
    writeOwnerChange({ ...change, stage: "cleared" });
  }
  const returning = to !== null && (await bringBack(to));
  if (!returning) keepLanguage(language, region);
  // The copy on disk is read back at launch when it is the newer one.
  await writeSettingsFile(localStorage.getItem(MIRROR_KEY) ?? "");
  finishOwnerChange(to, SESSION_KEY);
  await flushSecrets();
  if (to !== null) sessionStorage.setItem(ARRIVED_KEY, "1");
  await dropParked(to ?? from);
  await flushSecrets();
  return true;
}

function takeFlag(key: string): boolean {
  const set = sessionStorage.getItem(key) !== null;
  sessionStorage.removeItem(key);
  return set;
}

/** This launch follows a change of owner: the newcomer's profiles have still to come down. */
export const takeArrived = () => takeFlag(ARRIVED_KEY);
/** The last sign-in was refused because the other account's things could not be put away. */
export const takeChangeFailed = () => takeFlag(FAILED_KEY);
