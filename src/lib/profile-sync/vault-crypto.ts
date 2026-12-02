import { getSecret, setSecret } from "@/lib/secret-store";

/**
 * The vault carries what a Harbor sign-in must bring to a new device but the server must
 * never read: each profile's Stremio session, its API keys, its custom script. It is
 * sealed on the device with a key derived from the Harbor account password, so the
 * server (run by upstream, not by the user) only ever holds ciphertext it cannot read or
 * alter.
 *
 * The key is derived once, whenever the password is typed (sign up, sign in, recovery,
 * password change), and kept in the secret store beside the sessions it protects, so the
 * device can seal later changes without asking for the password again. The salt is the
 * account id: every device derives the same key from the same password, and a new
 * password yields a new key, so devices on an old password can no longer open new seals.
 */
const KEY_PREFIX = "harbor.vault-key.v1.";
const ITERATIONS = 600_000;
const CONTEXT = new TextEncoder().encode("harbor-sync-vault-v1");

export type SealedVault = { v: 1; iv: string; ct: string };

function toBase64(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s);
}

function fromBase64(text: string): Uint8Array<ArrayBuffer> {
  const s = atob(text);
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i += 1) out[i] = s.charCodeAt(i);
  return out;
}

export async function deriveVaultKeyBytes(password: string, accountId: string): Promise<string> {
  const base = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(password),
    "PBKDF2",
    false,
    ["deriveBits"],
  );
  const bits = await crypto.subtle.deriveBits(
    {
      name: "PBKDF2",
      hash: "SHA-256",
      salt: new TextEncoder().encode(`harbor-vault:${accountId}`),
      iterations: ITERATIONS,
    },
    base,
    256,
  );
  return toBase64(new Uint8Array(bits));
}

const listeners = new Set<() => void>();

/** Keep the key for this account. Called with the password wherever it is typed. */
export async function rememberVaultKey(password: string, accountId: string): Promise<void> {
  if (!password || !accountId) return;
  try {
    setSecret(KEY_PREFIX + accountId, await deriveVaultKeyBytes(password, accountId));
    for (const fn of listeners) fn();
  } catch {
    // No WebCrypto: this device cannot seal, and the rest of sync is unaffected.
  }
}

/** Whether this device can seal and open the vault for this account. */
export function hasVaultKey(accountId: string | null | undefined): boolean {
  return !!accountId && !!getSecret(KEY_PREFIX + accountId);
}

export function onVaultKeyChanged(fn: () => void): () => void {
  listeners.add(fn);
  return () => {
    listeners.delete(fn);
  };
}

export async function vaultKeyFor(accountId: string | null | undefined): Promise<CryptoKey | null> {
  if (!accountId) return null;
  const raw = getSecret(KEY_PREFIX + accountId);
  if (!raw) return null;
  try {
    return await crypto.subtle.importKey("raw", fromBase64(raw), "AES-GCM", false, [
      "encrypt",
      "decrypt",
    ]);
  } catch {
    return null;
  }
}

export async function sealVault(key: CryptoKey, payload: unknown): Promise<SealedVault> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv, additionalData: CONTEXT },
    key,
    new TextEncoder().encode(JSON.stringify(payload)),
  );
  return { v: 1, iv: toBase64(iv), ct: toBase64(new Uint8Array(ct)) };
}

/** Null when this key did not seal it (another password) or it was altered. */
export async function openVault(key: CryptoKey, sealed: SealedVault): Promise<unknown> {
  try {
    const plain = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: fromBase64(sealed.iv), additionalData: CONTEXT },
      key,
      fromBase64(sealed.ct),
    );
    return JSON.parse(new TextDecoder().decode(plain)) as unknown;
  } catch {
    return null;
  }
}

export function isSealedVault(value: unknown): value is SealedVault {
  if (!value || typeof value !== "object") return false;
  const v = value as Record<string, unknown>;
  return v.v === 1 && typeof v.iv === "string" && typeof v.ct === "string";
}
