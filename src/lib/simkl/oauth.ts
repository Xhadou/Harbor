import { safeFetch } from "@/lib/safe-fetch";
import { SIMKL_API_BASE, SIMKL_CLIENT_ID } from "./config";
import type { SimklSession } from "./types";

export const SIMKL_SCOPE = "media:read media:write";

export type SimklOauthReply = { status: number; data: Record<string, unknown> };

/** Simkl's sign-in calls (RFC 8628 and the refresh grant): form-encoded, never with a token. */
export async function simklOauth(
  path: "/oauth2/device" | "/oauth2/token",
  form: Record<string, string>,
): Promise<SimklOauthReply> {
  const res = await safeFetch(`${SIMKL_API_BASE}${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ client_id: SIMKL_CLIENT_ID, ...form }).toString(),
  });
  const data = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  return { status: res.status, data };
}

export function sessionFromTokens(
  data: Record<string, unknown>,
  keep?: Pick<SimklSession, "refreshToken" | "username">,
): SimklSession | null {
  const access = data.access_token;
  const refresh = data.refresh_token ?? keep?.refreshToken;
  if (typeof access !== "string" || typeof refresh !== "string") return null;
  return {
    app: SIMKL_CLIENT_ID,
    accessToken: access,
    refreshToken: refresh,
    expiresAt: Date.now() + (Number(data.expires_in) || 0) * 1000,
    username: keep?.username ?? null,
  };
}
