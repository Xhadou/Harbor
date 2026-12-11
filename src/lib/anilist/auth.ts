import { ANILIST_AUTHORIZE_URL, ANILIST_CLIENT_ID } from "./config";
import { fetchViewer } from "./queries";
import { setSession } from "./session";
import type { AnilistSession } from "./types";

// AniList tokens last a year and cannot be renewed.
const DEFAULT_TOKEN_TTL_SEC = 31536000;

/**
 * The implicit grant: AniList hands the token to the person's browser, so Harbor needs no
 * secret and no server to exchange a code. They paste what it gave them back here.
 */
export function buildAuthorizeUrl(): string {
  const params = new URLSearchParams({ client_id: ANILIST_CLIENT_ID, response_type: "token" });
  return `${ANILIST_AUTHORIZE_URL}?${params.toString()}`;
}

/** The token from the address AniList sent the browser to, or from the token on its own. */
export function extractAnilistToken(input: string): string {
  const trimmed = input.trim();
  if (!trimmed) return "";
  const fromUrl = /(?:^|[?&#])access_token=([^&\s#]+)/.exec(trimmed);
  if (fromUrl) {
    try {
      return decodeURIComponent(fromUrl[1]).trim();
    } catch {
      return fromUrl[1].trim();
    }
  }
  return trimmed.replace(/^["'\s]+|["'\s]+$/g, "");
}

/** When the token ends: its own claim, else the address's `expires_in`, else a year. */
function tokenLifetimeEndsAt(token: string, pasted: string, now: number): number {
  try {
    const payload = JSON.parse(atob(token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/")));
    if (typeof payload.exp === "number") return payload.exp * 1000;
  } catch {
    // Not a readable token: fall through.
  }
  const seconds = Number(/[?&#]expires_in=(\d+)/.exec(pasted)?.[1]);
  return now + (seconds > 0 ? seconds : DEFAULT_TOKEN_TTL_SEC) * 1000;
}

export async function completeAuthorization(pasted: string): Promise<AnilistSession> {
  const accessToken = extractAnilistToken(pasted);
  if (!accessToken) throw new Error("Paste the address or token from AniList to continue");
  const viewer = await fetchViewer(accessToken).catch(() => {
    throw new Error("AniList did not accept that token. Authorize again and paste the newest one.");
  });
  const now = Date.now();
  const session: AnilistSession = {
    accessToken,
    createdAt: now,
    expiresAt: tokenLifetimeEndsAt(accessToken, pasted, now),
    userId: viewer.id,
    userName: viewer.name,
    avatar: viewer.avatar,
  };
  setSession(session);
  return session;
}
