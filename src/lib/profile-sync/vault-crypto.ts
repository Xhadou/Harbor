import { getSecret, setSecret } from "@/lib/secret-store";

/**
 * The account vault carries what a new device needs but the sync server must never read
 * or alter: each profile's Stremio session, API keys, custom script.
 *
 * The vault key is 32 random bytes made on the first device and never sent anywhere
 * unwrapped. A new device gets it one of three ways:
 *  - the password: the vault key wrapped under a value derived from it on the device
 *    (account/password-keys.ts) is kept on the server, which is never sent that value or the
 *    password. Someone holding the server's data can only guess passwords, slowly.
 *  - a device that has it hands it over (link): the new device shows a one-time code, the
 *    user types it on the other device. The code never touches the server and
 *    authenticates both directions, so a server in the middle can neither receive the key
 *    nor slip the new device a key of its own.
 *  - the recovery key: the vault key wrapped under it is kept on the server, which cannot
 *    open it (120 random bits).
 *
 * Every primitive is WebCrypto: AES-256-GCM, PBKDF2 and HKDF-SHA256, HMAC-SHA256, ECDH P-256.
 */

const KEY_PREFIX = "harbor.vault-key.v2.";
const LEGACY_KEY_PREFIX = "harbor.vault-key.v1.";
const PASSWORD_KEY_PREFIX = "harbor.vault-password.v1.";
const enc = new TextEncoder();
const dec = new TextDecoder();

// ---------------------------------------------------------------- encoding

/** A byte at a time is a long, slow string build for a sealed document; 32 KB slices are not. */
const BASE64_SLICE = 0x8000;

export function toBase64(bytes: Uint8Array): string {
  let s = "";
  for (let i = 0; i < bytes.length; i += BASE64_SLICE) {
    s += String.fromCharCode.apply(
      null,
      bytes.subarray(i, i + BASE64_SLICE) as unknown as number[],
    );
  }
  return btoa(s);
}

export function fromBase64(text: string): Uint8Array<ArrayBuffer> {
  const s = atob(text);
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i += 1) out[i] = s.charCodeAt(i);
  return out;
}

/** No I, O, 0 or 1: nothing a person can misread. 32 symbols, 5 bits each. */
const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

export function randomCode(length: number): string {
  const bytes = crypto.getRandomValues(new Uint8Array(length));
  let out = "";
  for (const b of bytes) out += ALPHABET[b & 31];
  return out;
}

/** What the user typed, without spaces or dashes; null if it is not a code. */
export function normalizeCode(input: string, length: number): string | null {
  const s = input.toUpperCase().replace(/[\s-]/g, "");
  if (s.length !== length) return null;
  for (const ch of s) if (!ALPHABET.includes(ch)) return null;
  return s;
}

export function formatCode(code: string): string {
  return code.match(/.{1,4}/g)?.join("-") ?? code;
}

/** 16 symbols, 80 bits: typed once on the other device. */
export const LINK_CODE_LENGTH = 16;
/** 24 symbols, 120 bits: kept by the user. */
export const RECOVERY_CODE_LENGTH = 24;

// ---------------------------------------------------------------- primitives

async function hkdfBytes(
  secret: Uint8Array<ArrayBuffer>,
  salt: Uint8Array<ArrayBuffer>,
  info: string,
) {
  const base = await crypto.subtle.importKey("raw", secret, "HKDF", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits(
    { name: "HKDF", hash: "SHA-256", salt, info: enc.encode(info) },
    base,
    256,
  );
  return new Uint8Array(bits);
}

function aesKey(raw: Uint8Array<ArrayBuffer>): Promise<CryptoKey> {
  return crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt", "decrypt"]);
}

function hmacKey(raw: Uint8Array<ArrayBuffer>): Promise<CryptoKey> {
  return crypto.subtle.importKey("raw", raw, { name: "HMAC", hash: "SHA-256" }, false, [
    "sign",
    "verify",
  ]);
}

async function aesSeal(key: CryptoKey, plain: Uint8Array<ArrayBuffer>, aad: string) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv, additionalData: enc.encode(aad) },
    key,
    plain,
  );
  return { iv: toBase64(iv), ct: toBase64(new Uint8Array(ct)) };
}

async function aesOpen(
  key: CryptoKey,
  sealed: { iv: string; ct: string },
  aad: string,
): Promise<Uint8Array<ArrayBuffer> | null> {
  try {
    const plain = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: fromBase64(sealed.iv), additionalData: enc.encode(aad) },
      key,
      fromBase64(sealed.ct),
    );
    return new Uint8Array(plain);
  } catch {
    return null;
  }
}

/** A short public name for a vault key, to tell whether two devices hold the same one. */
export async function keyIdOf(raw: Uint8Array<ArrayBuffer>): Promise<string> {
  const data = new Uint8Array(enc.encode("harbor-vault-kid|").length + raw.length);
  data.set(enc.encode("harbor-vault-kid|"));
  data.set(raw, enc.encode("harbor-vault-kid|").length);
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", data));
  return toBase64(digest.slice(0, 12));
}

// ---------------------------------------------------------------- the key on this device

const listeners = new Set<() => void>();

function emit(): void {
  for (const fn of listeners) fn();
}

export function onVaultKeyChanged(fn: () => void): () => void {
  listeners.add(fn);
  return () => {
    listeners.delete(fn);
  };
}

export function newVaultKey(): Uint8Array<ArrayBuffer> {
  return crypto.getRandomValues(new Uint8Array(32));
}

function readKey(name: string): Uint8Array<ArrayBuffer> | null {
  const raw = getSecret(name);
  if (!raw) return null;
  try {
    const bytes = fromBase64(raw);
    return bytes.length === 32 ? bytes : null;
  } catch {
    return null;
  }
}

export function readVaultKey(accountId: string | null | undefined): Uint8Array<ArrayBuffer> | null {
  return accountId ? readKey(KEY_PREFIX + accountId) : null;
}

/** What this account's password unlocks the vault key with; kept from sign-in. */
export function readPasswordKey(accountId: string): Uint8Array<ArrayBuffer> | null {
  return readKey(PASSWORD_KEY_PREFIX + accountId);
}

export function storePasswordKey(accountId: string, raw: Uint8Array): void {
  setSecret(PASSWORD_KEY_PREFIX + accountId, toBase64(raw));
  emit();
}

export function storeVaultKey(accountId: string, raw: Uint8Array<ArrayBuffer>): void {
  setSecret(KEY_PREFIX + accountId, toBase64(raw));
  emit();
}

export function forgetVaultKey(accountId: string): void {
  setSecret(KEY_PREFIX + accountId, null);
  setSecret(PASSWORD_KEY_PREFIX + accountId, null);
  emit();
}

/**
 * The first build derived the key from the Harbor password, which the server sees. Such a
 * key protects nothing from the server and is dropped; nothing sealed with it is reused.
 */
export function dropLegacyVaultKey(accountId: string | null | undefined): void {
  if (accountId && getSecret(LEGACY_KEY_PREFIX + accountId)) {
    setSecret(LEGACY_KEY_PREFIX + accountId, null);
  }
}

// ---------------------------------------------------------------- vault documents

export type SealedVault = { v: 2; kid: string; iv: string; ct: string };

export function isSealedVault(value: unknown): value is SealedVault {
  if (!value || typeof value !== "object") return false;
  const v = value as Record<string, unknown>;
  return (
    v.v === 2 && typeof v.kid === "string" && typeof v.iv === "string" && typeof v.ct === "string"
  );
}

/**
 * `context` names whose vault this is (account and profile). It is authenticated with the
 * contents, so the server cannot move one profile's sealed sign-in onto another profile.
 */
export async function sealVault(
  raw: Uint8Array<ArrayBuffer>,
  context: string,
  payload: unknown,
): Promise<SealedVault> {
  const sealed = await aesSeal(
    await aesKey(raw),
    enc.encode(JSON.stringify(payload)),
    `harbor-vault-v2|${context}`,
  );
  return { v: 2, kid: await keyIdOf(raw), ...sealed };
}

/** Null unless this key sealed it, for this context, unaltered. */
export async function openVault(
  raw: Uint8Array<ArrayBuffer>,
  context: string,
  sealed: SealedVault,
): Promise<unknown> {
  if (sealed.kid !== (await keyIdOf(raw))) return null;
  const plain = await aesOpen(await aesKey(raw), sealed, `harbor-vault-v2|${context}`);
  if (!plain) return null;
  try {
    return JSON.parse(dec.decode(plain)) as unknown;
  } catch {
    return null;
  }
}

// ---------------------------------------------------------------- recovery key

export type RecoveryWrap = { v: 1; kid: string; salt: string; iv: string; ct: string };

export function isRecoveryWrap(value: unknown): value is RecoveryWrap {
  if (!value || typeof value !== "object") return false;
  const v = value as Record<string, unknown>;
  return (
    v.v === 1 &&
    typeof v.kid === "string" &&
    typeof v.salt === "string" &&
    typeof v.iv === "string" &&
    typeof v.ct === "string"
  );
}

async function recoveryAesKey(code: string, salt: Uint8Array<ArrayBuffer>, accountId: string) {
  // 120 random bits need no slow KDF: there is nothing to guess faster than the key itself.
  return aesKey(await hkdfBytes(enc.encode(code), salt, `harbor-vault-recovery|${accountId}`));
}

export async function wrapWithRecovery(
  raw: Uint8Array<ArrayBuffer>,
  code: string,
  accountId: string,
): Promise<RecoveryWrap> {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const sealed = await aesSeal(
    await recoveryAesKey(code, salt, accountId),
    raw,
    `harbor-vault-recovery|${accountId}`,
  );
  return { v: 1, kid: await keyIdOf(raw), salt: toBase64(salt), ...sealed };
}

export async function unwrapWithRecovery(
  wrap: RecoveryWrap,
  code: string,
  accountId: string,
): Promise<Uint8Array<ArrayBuffer> | null> {
  const raw = await aesOpen(
    await recoveryAesKey(code, fromBase64(wrap.salt), accountId),
    wrap,
    `harbor-vault-recovery|${accountId}`,
  );
  if (!raw || raw.length !== 32 || (await keyIdOf(raw)) !== wrap.kid) return null;
  return raw;
}

// ---------------------------------------------------------------- password

export type PasswordWrap = { v: 1; kid: string; iv: string; ct: string };

export function isPasswordWrap(value: unknown): value is PasswordWrap {
  if (!value || typeof value !== "object") return false;
  const v = value as Record<string, unknown>;
  return (
    v.v === 1 && typeof v.kid === "string" && typeof v.iv === "string" && typeof v.ct === "string"
  );
}

export async function wrapWithPassword(
  raw: Uint8Array<ArrayBuffer>,
  wrapKey: Uint8Array<ArrayBuffer>,
  accountId: string,
): Promise<PasswordWrap> {
  const sealed = await aesSeal(await aesKey(wrapKey), raw, `harbor-vault-password|${accountId}`);
  return { v: 1, kid: await keyIdOf(raw), ...sealed };
}

export async function unwrapWithPassword(
  wrap: PasswordWrap,
  wrapKey: Uint8Array<ArrayBuffer>,
  accountId: string,
): Promise<Uint8Array<ArrayBuffer> | null> {
  const raw = await aesOpen(await aesKey(wrapKey), wrap, `harbor-vault-password|${accountId}`);
  if (!raw || raw.length !== 32 || (await keyIdOf(raw)) !== wrap.kid) return null;
  return raw;
}

// ---------------------------------------------------------------- linking a device

export type LinkRequest = { id: string; pub: string; name: string; at: number; mac: string };
export type LinkResponse = {
  id: string;
  pub: string;
  iv: string;
  ct: string;
  mac: string;
  at: number;
};

async function linkMacKey(code: string, id: string): Promise<CryptoKey> {
  return hmacKey(await hkdfBytes(enc.encode(code), enc.encode(id), "harbor-vault-link-mac"));
}

async function mac(key: CryptoKey, parts: string[]): Promise<string> {
  const sig = await crypto.subtle.sign("HMAC", key, enc.encode(parts.join("|")));
  return toBase64(new Uint8Array(sig));
}

async function macOk(key: CryptoKey, parts: string[], tag: string): Promise<boolean> {
  try {
    return await crypto.subtle.verify("HMAC", key, fromBase64(tag), enc.encode(parts.join("|")));
  } catch {
    return false;
  }
}

function newEcdh(): Promise<CryptoKeyPair> {
  return crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, false, [
    "deriveBits",
  ]) as Promise<CryptoKeyPair>;
}

async function exportPub(key: CryptoKey): Promise<string> {
  return toBase64(new Uint8Array(await crypto.subtle.exportKey("raw", key)));
}

async function importPub(pub: string): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    "raw",
    fromBase64(pub),
    { name: "ECDH", namedCurve: "P-256" },
    false,
    [],
  );
}

async function transportKey(
  privateKey: CryptoKey,
  peerPub: string,
  code: string,
  id: string,
): Promise<CryptoKey> {
  const shared = new Uint8Array(
    await crypto.subtle.deriveBits(
      { name: "ECDH", public: await importPub(peerPub) },
      privateKey,
      256,
    ),
  );
  // The code goes into the key too: even a broken MAC check could not hand over the key.
  const salt = new Uint8Array([...enc.encode(id), ...enc.encode(code)]);
  return aesKey(await hkdfBytes(shared, salt, "harbor-vault-link-key"));
}

/** The new device: a request to publish, the code to show, and the key to keep in memory. */
export async function createLinkRequest(
  name: string,
): Promise<{ code: string; request: LinkRequest; privateKey: CryptoKey }> {
  const code = randomCode(LINK_CODE_LENGTH);
  const id = randomCode(16);
  const pair = await newEcdh();
  const pub = await exportPub(pair.publicKey);
  const at = Date.now();
  const tag = await mac(await linkMacKey(code, id), ["req", id, pub, name, String(at)]);
  return { code, request: { id, pub, name, at, mac: tag }, privateKey: pair.privateKey };
}

/** The device that has the key: is this the request whose code the user typed? */
export async function linkRequestMatches(request: LinkRequest, code: string): Promise<boolean> {
  return macOk(
    await linkMacKey(code, request.id),
    ["req", request.id, request.pub, request.name, String(request.at)],
    request.mac,
  );
}

export async function answerLinkRequest(
  request: LinkRequest,
  code: string,
  raw: Uint8Array<ArrayBuffer>,
): Promise<LinkResponse | null> {
  if (!(await linkRequestMatches(request, code))) return null;
  const pair = await newEcdh();
  const pub = await exportPub(pair.publicKey);
  const sealed = await aesSeal(
    await transportKey(pair.privateKey, request.pub, code, request.id),
    raw,
    `harbor-vault-link|${request.id}|${request.pub}|${pub}`,
  );
  const at = Date.now();
  const tag = await mac(await linkMacKey(code, request.id), [
    "res",
    request.id,
    request.pub,
    pub,
    sealed.iv,
    sealed.ct,
    String(at),
  ]);
  return { id: request.id, pub, ...sealed, mac: tag, at };
}

/** The new device: the vault key, or null if this response is not from a device the user typed the code on. */
export async function openLinkResponse(
  response: LinkResponse,
  request: LinkRequest,
  privateKey: CryptoKey,
  code: string,
): Promise<Uint8Array<ArrayBuffer> | null> {
  if (response.id !== request.id) return null;
  const ok = await macOk(
    await linkMacKey(code, request.id),
    ["res", request.id, request.pub, response.pub, response.iv, response.ct, String(response.at)],
    response.mac,
  );
  if (!ok) return null;
  try {
    const raw = await aesOpen(
      await transportKey(privateKey, response.pub, code, request.id),
      response,
      `harbor-vault-link|${request.id}|${request.pub}|${response.pub}`,
    );
    return raw && raw.length === 32 ? raw : null;
  } catch {
    return null;
  }
}
