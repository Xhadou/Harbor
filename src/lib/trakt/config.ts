export const TRAKT_API_BASE = "https://api.trakt.tv";
/** Sign-in calls only; everything else stays on the API host. */
export const TRAKT_AUTH_BASE = "https://auth.trakt.tv";
export const TRAKT_API_VERSION = "2";
/**
 * This fork's own Trakt app (Trackers.kt has the same). It has no secret: Trakt's device sign-in
 * and refresh take the id alone, and a secret must not ship inside an app.
 */
export const TRAKT_CLIENT_ID = "CQlkYr2ZizfUEaa4MAnW_dGxMbtwG_Vhwbr8UwN66FQ";
export const TRAKT_REDIRECT_URI = "urn:ietf:wg:oauth:2.0:oob";
export const TRAKT_VERIFY_URL = `${TRAKT_AUTH_BASE}/activate`;
export const REFRESH_THRESHOLD_SEC = 14 * 24 * 60 * 60;
export const WRITE_MIN_INTERVAL_MS = 1000;
