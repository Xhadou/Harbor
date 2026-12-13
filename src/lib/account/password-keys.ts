/**
 * The Harbor password never leaves the device. Two unrelated values come out of it: one the
 * server checks at sign-in, and one that locks the vault key (profile-sync/vault-crypto.ts),
 * which the server is never sent and cannot work out from the first.
 *
 * android-tv's PasswordKeys.kt must give the same bytes; both are held to one reference value.
 */

/** Spent by the device, so that guessing a password from what the server holds stays slow. */
const ITERATIONS = 600_000;
const LABEL = "harbor-account-v1";

const enc = new TextEncoder();

export type PasswordKeys = { authKey: string; wrapKey: Uint8Array<ArrayBuffer> };

export async function derivePasswordKeys(
  username: string,
  password: string,
): Promise<PasswordKeys> {
  const material = await crypto.subtle.importKey(
    "raw",
    enc.encode(password.normalize("NFC")),
    "PBKDF2",
    false,
    ["deriveBits"],
  );
  const salt = enc.encode(`${LABEL}|${username.trim().toLowerCase()}`);
  const master = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt, iterations: ITERATIONS },
    material,
    256,
  );
  const base = await crypto.subtle.importKey("raw", master, "HKDF", false, ["deriveBits"]);
  const expand = async (info: string) =>
    new Uint8Array(
      await crypto.subtle.deriveBits(
        { name: "HKDF", hash: "SHA-256", salt: enc.encode(LABEL), info: enc.encode(info) },
        base,
        256,
      ),
    );
  const auth = await expand("harbor-auth-v1");
  const authKey = btoa(String.fromCharCode(...auth))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
  return { authKey, wrapKey: await expand("harbor-vault-password-v1") };
}

/**
 * Posts a request that proves or sets a password. An account made before passwords stayed
 * on the device answers `password_upgrade`; only then is the password sent, once, so the
 * server can check it a last time and keep the derived value instead.
 */
export async function sendPassword<T>(
  post: (body: Record<string, unknown>) => Promise<T>,
  username: string,
  password: string,
  fields: Record<string, unknown> = {},
): Promise<{ data: T; keys: PasswordKeys }> {
  const keys = await derivePasswordKeys(username, password);
  const body = { ...fields, username, authKey: keys.authKey };
  try {
    return { data: await post(body), keys };
  } catch (e) {
    if ((e as Error)?.message !== "password_upgrade") throw e;
    return { data: await post({ ...body, password }), keys };
  }
}
