import { currentAuthor } from "@/lib/theme-auth";
import { setItemWithRecovery } from "@/lib/storage-recovery";
import { readJson } from "./keys";
import { markSectionDirty, requestSyncPull } from "./scheduler";
import type { SectionAdapter } from "./types";
import {
  LINK_CODE_LENGTH,
  RECOVERY_CODE_LENGTH,
  answerLinkRequest,
  createLinkRequest,
  dropLegacyVaultKey,
  forgetVaultKey,
  isPasswordWrap,
  isRecoveryWrap,
  keyIdOf,
  linkRequestMatches,
  newVaultKey,
  normalizeCode,
  onVaultKeyChanged,
  openLinkResponse,
  randomCode,
  readPasswordKey,
  readVaultKey,
  storePasswordKey,
  storeVaultKey,
  unwrapWithPassword,
  unwrapWithRecovery,
  wrapWithPassword,
  wrapWithRecovery,
  type LinkRequest,
  type LinkResponse,
  type PasswordWrap,
  type RecoveryWrap,
} from "./vault-crypto";

/**
 * Account-level state of the vault, on the server as two account sections:
 *  - vaultkeys: which key the account uses (its id) and that key wrapped under the
 *    recovery key and under the password. None of it lets the server open anything.
 *  - vaultlink: devices asking for the key and the answers sealed to them, kept for
 *    LINK_TTL_MS. A request carries a public key; an answer is readable only by the device
 *    that holds the matching private key and the code the user typed.
 */
const KEYS_LOCAL = "harbor.sync.vaultkeys";
const LINK_LOCAL = "harbor.sync.vaultlink";
const LINK_TTL_MS = 15 * 60_000;

export type VaultKeysDoc = { kid: string; recovery: RecoveryWrap; password?: PasswordWrap };
type LinkDoc = { requests: Record<string, LinkRequest>; responses: Record<string, LinkResponse> };

function accountId(): string | null {
  return currentAuthor()?.id ?? null;
}

function readKeysDoc(): VaultKeysDoc | null {
  const doc = readJson<VaultKeysDoc | null>(KEYS_LOCAL, null);
  return doc && typeof doc.kid === "string" && isRecoveryWrap(doc.recovery) ? doc : null;
}

function writeKeysDoc(doc: VaultKeysDoc | null): void {
  if (doc) setItemWithRecovery(KEYS_LOCAL, JSON.stringify(doc));
  else localStorage.removeItem(KEYS_LOCAL);
  emit();
}

function fresh<T extends { at: number }>(map: Record<string, T> | undefined): Record<string, T> {
  const out: Record<string, T> = {};
  const now = Date.now();
  for (const [id, v] of Object.entries(map ?? {})) {
    if (v && typeof v.at === "number" && now - v.at < LINK_TTL_MS) out[id] = v;
  }
  return out;
}

function normalizeLink(raw: unknown): LinkDoc {
  const d = (raw && typeof raw === "object" ? raw : {}) as Partial<LinkDoc>;
  return { requests: fresh(d.requests), responses: fresh(d.responses) };
}

function readLinkDoc(): LinkDoc {
  return normalizeLink(readJson<unknown>(LINK_LOCAL, null));
}

function writeLinkDoc(doc: LinkDoc): void {
  setItemWithRecovery(LINK_LOCAL, JSON.stringify(normalizeLink(doc)));
  emit();
}

const listeners = new Set<() => void>();
function emit(): void {
  for (const fn of listeners) fn();
}

export function subscribeVaultState(fn: () => void): () => void {
  listeners.add(fn);
  const off = onVaultKeyChanged(fn);
  return () => {
    listeners.delete(fn);
    off();
  };
}

// ---------------------------------------------------------------- state

export type VaultState =
  /** Nobody on the account has set it up yet. */
  | "off"
  /** The account has a key; this device does not (or holds an older one). */
  | "locked"
  | "ready";

let keyIdCache: { raw: string; kid: string } | null = null;

async function localKeyId(raw: Uint8Array<ArrayBuffer>): Promise<string> {
  const tag = raw.join(",");
  if (keyIdCache?.raw === tag) return keyIdCache.kid;
  const kid = await keyIdOf(raw);
  keyIdCache = { raw: tag, kid };
  return kid;
}

export async function vaultState(): Promise<VaultState> {
  const id = accountId();
  dropLegacyVaultKey(id);
  const doc = readKeysDoc();
  const raw = readVaultKey(id);
  if (!doc) return raw ? "ready" : "off";
  if (!raw) return "locked";
  return (await localKeyId(raw)) === doc.kid ? "ready" : "locked";
}

/** The key to seal and open profile vaults with, only when it is the account's current one. */
export async function usableVaultKey(): Promise<Uint8Array<ArrayBuffer> | null> {
  return (await vaultState()) === "ready" ? readVaultKey(accountId()) : null;
}

export function vaultAccountId(): string | null {
  return accountId();
}

// ---------------------------------------------------------------- setup and recovery

/** Writes the account's record for `raw` and returns the recovery key made with it. */
async function createRecord(id: string, raw: Uint8Array<ArrayBuffer>): Promise<string> {
  const code = randomCode(RECOVERY_CODE_LENGTH);
  const recovery = await wrapWithRecovery(raw, code, id);
  const wrapKey = readPasswordKey(id);
  const password = wrapKey ? await wrapWithPassword(raw, wrapKey, id) : undefined;
  storeVaultKey(id, raw);
  writeKeysDoc({ kid: recovery.kid, recovery, ...(password ? { password } : {}) });
  markSectionDirty("vaultkeys");
  return code;
}

/** First device on the account. Returns the recovery key, to be shown once. */
export async function setUpVault(): Promise<string> {
  const id = accountId();
  if (!id) throw new Error("Sign in to Harbor first.");
  if (readKeysDoc())
    throw new Error("This account already has a key. Approve this device instead.");
  return createRecord(id, newVaultKey());
}

/** A new recovery key for the same vault key; the old one stops working. */
export async function replaceRecoveryKey(): Promise<string> {
  const id = accountId();
  const raw = await usableVaultKey();
  if (!id || !raw) throw new Error("This device does not have the key.");
  const code = randomCode(RECOVERY_CODE_LENGTH);
  const recovery = await wrapWithRecovery(raw, code, id);
  writeKeysDoc({ ...readKeysDoc(), kid: recovery.kid, recovery });
  markSectionDirty("vaultkeys");
  return code;
}

// ---------------------------------------------------------------- password

export function rememberPasswordKey(id: string, wrapKey: Uint8Array): void {
  storePasswordKey(id, wrapKey);
}

export function hasPasswordKey(): boolean {
  const id = accountId();
  return !!id && !!readPasswordKey(id);
}

/**
 * With the password's key this device can turn the vault on, open it, or lock the key it
 * already has to the current password (the first time, and after a password change).
 */
async function settleWithPassword(held: boolean): Promise<void> {
  const id = accountId();
  const wrapKey = id ? readPasswordKey(id) : null;
  if (!id || !wrapKey) return;
  const doc = readKeysDoc();
  if (!doc) {
    // One this build cannot read is left alone.
    if (!held) await createRecord(id, readVaultKey(id) ?? newVaultKey());
    return;
  }
  const wrap = isPasswordWrap(doc.password) ? doc.password : null;
  const opened = wrap ? await unwrapWithPassword(wrap, wrapKey, id) : null;
  const current = opened && wrap?.kid === doc.kid ? opened : null;
  const raw = await usableVaultKey();
  if (!raw) {
    if (current) storeVaultKey(id, current);
  } else if (!current) {
    writeKeysDoc({ ...doc, password: await wrapWithPassword(raw, wrapKey, id) });
    markSectionDirty("vaultkeys");
  }
}

export async function unlockWithRecoveryKey(input: string): Promise<boolean> {
  const id = accountId();
  const doc = readKeysDoc();
  const code = normalizeCode(input, RECOVERY_CODE_LENGTH);
  if (!id || !doc || !code) return false;
  const raw = await unwrapWithRecovery(doc.recovery, code, id);
  if (!raw) return false;
  storeVaultKey(id, raw);
  return true;
}

// ---------------------------------------------------------------- linking

let pending: { request: LinkRequest; code: string; privateKey: CryptoKey } | null = null;

/** The new device asks. Returns the code to show; call checkLinkAnswer until it is true. */
export async function requestLink(deviceName: string): Promise<string> {
  const created = await createLinkRequest(deviceName.slice(0, 60));
  pending = created;
  const doc = readLinkDoc();
  doc.requests[created.request.id] = created.request;
  writeLinkDoc(doc);
  markSectionDirty("vaultlink");
  return created.code;
}

export function cancelLink(): void {
  if (!pending) return;
  const doc = readLinkDoc();
  delete doc.requests[pending.request.id];
  delete doc.responses[pending.request.id];
  pending = null;
  writeLinkDoc(doc);
  markSectionDirty("vaultlink");
}

export async function checkLinkAnswer(): Promise<boolean> {
  const id = accountId();
  if (!pending || !id) return false;
  requestSyncPull();
  const response = readLinkDoc().responses[pending.request.id];
  if (!response) return false;
  const raw = await openLinkResponse(response, pending.request, pending.privateKey, pending.code);
  if (!raw) return false;
  const doc = readKeysDoc();
  if (doc && (await keyIdOf(raw)) !== doc.kid) return false;
  storeVaultKey(id, raw);
  cancelLink();
  return true;
}

/**
 * The device with the key, after the user typed the code the new device shows. Returns
 * the new device's name, or null when no waiting request matches that code yet.
 */
export async function approveLink(input: string): Promise<string | null> {
  const code = normalizeCode(input, LINK_CODE_LENGTH);
  const raw = await usableVaultKey();
  if (!code || !raw) return null;
  requestSyncPull();
  const doc = readLinkDoc();
  for (const request of Object.values(doc.requests)) {
    if (!(await linkRequestMatches(request, code))) continue;
    const response = await answerLinkRequest(request, code, raw);
    if (!response) return null;
    doc.responses[request.id] = response;
    writeLinkDoc(doc);
    markSectionDirty("vaultlink");
    return request.name;
  }
  return null;
}

// ---------------------------------------------------------------- sign-out

/**
 * An explicit Harbor sign-out forgets this account's key on this device, unless another
 * profile here is still signed in to the same account.
 */
export function forgetVaultKeyOnSignOut(
  signedOutAccountId: string,
  stillSignedIn: (accountId: string) => boolean,
): void {
  if (stillSignedIn(signedOutAccountId)) return;
  forgetVaultKey(signedOutAccountId);
}

// ---------------------------------------------------------------- sections

export const vaultKeysSection: SectionAdapter = {
  read: () => readKeysDoc(),
  write: (_profileId, value) => {
    const doc = value as VaultKeysDoc | null;
    if (!doc || typeof doc.kid !== "string" || !isRecoveryWrap(doc.recovery)) return true;
    writeKeysDoc(doc);
    return true;
  },
  afterPull: async (held) => {
    // A record the account does not have, for a key this device does not have, was left by
    // another account. Keeping it would lock every device with no key that could open it.
    if (!held && readKeysDoc() && (await vaultState()) === "locked") writeKeysDoc(null);
    await settleWithPassword(held);
  },
};

export const vaultLinkSection: SectionAdapter = {
  read: () => {
    const doc = readLinkDoc();
    return Object.keys(doc.requests).length || Object.keys(doc.responses).length ? doc : null;
  },
  write: (_profileId, value) => {
    writeLinkDoc(normalizeLink(value));
    return true;
  },
  merge: (local, incoming) => {
    const a = normalizeLink(local);
    const b = normalizeLink(incoming);
    return {
      requests: { ...a.requests, ...b.requests },
      responses: { ...a.responses, ...b.responses },
    };
  },
};
