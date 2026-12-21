import {
  applyAuthResult,
  applyServerUser,
  currentAuthor,
  captureSessionScope,
  endedUsername,
  forgetDeletedAccount,
  refreshToken,
  type RawUser,
} from "@/lib/theme-auth";
import { rememberPasswordKey } from "@/lib/profile-sync/vault-keys";
import { requestSyncPull } from "@/lib/profile-sync/scheduler";
import { getJson, postJson } from "./client";
import { sendPassword } from "./password-keys";

type AuthResult = { token: string; refresh: string; user: RawUser };
type AuthResultWithCode = AuthResult & { recoveryCode: string };

async function authenticate<T extends AuthResult>(
  path: string,
  username: string,
  password: string,
  fields?: Record<string, unknown>,
): Promise<T> {
  const isCurrent = captureSessionScope();
  const { data, keys } = await sendPassword<T>(
    (body) => postJson<T>(path, body),
    username,
    password,
    fields,
  );
  if (!isCurrent()) throw new Error("Account changed");
  // Kept before the session is applied: applying it starts the pull that uses it.
  rememberPasswordKey(data.user.id, keys.wrapKey);
  applyAuthResult(data);
  return data;
}

/** The server is not sent the password, so only the app can hold it to a length. */
function checkNewPassword(password: string): void {
  if (password.length < 8) throw new Error("password_too_short");
}

export async function registerIdentity(
  username: string,
  password: string,
): Promise<{ recoveryCode: string }> {
  checkNewPassword(password);
  const d = await authenticate<AuthResultWithCode>("/identity/api/register", username, password);
  return { recoveryCode: d.recoveryCode };
}

export async function loginIdentity(username: string, password: string): Promise<void> {
  await authenticate("/identity/api/login", username, password);
}

/** The account the password is asked for; one Harbor signed this device out of still counts. */
export function accountUsername(): string | null {
  return currentAuthor()?.username ?? endedUsername();
}

/** For a device signed in before passwords unlocked the vault: the same sign-in, in place. */
export async function confirmPassword(password: string): Promise<void> {
  const username = accountUsername();
  if (!username) throw new Error("Sign in first.");
  await loginIdentity(username, password);
  requestSyncPull();
}

export async function recoverIdentity(
  username: string,
  recoveryCode: string,
  password: string,
): Promise<{ recoveryCode: string }> {
  checkNewPassword(password);
  const d = await authenticate<AuthResultWithCode>("/identity/api/recover", username, password, {
    recoveryCode,
  });
  return { recoveryCode: d.recoveryCode };
}

/**
 * Deletes the signed-in account and everything the service keeps for it. The password is asked
 * for again and, as at sign-in, is not sent.
 */
export async function deleteIdentity(password: string): Promise<void> {
  const username = currentAuthor()?.username;
  if (!username) throw new Error("auth_required");
  await sendPassword(
    (body) => postJson("/auth/delete-account", body, { bearer: true }),
    username,
    password,
  );
  forgetDeletedAccount();
}

export async function refreshSession(): Promise<void> {
  if (!(await refreshToken())) throw new Error("Session refresh failed.");
}

export async function fetchMe(): Promise<void> {
  const d = await getJson<{ user: RawUser }>("/identity/api/me", { bearer: true }).catch(
    () => null,
  );
  if (d?.user) applyServerUser(d.user);
}
