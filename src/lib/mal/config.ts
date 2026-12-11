export const MAL_AUTHORIZE_URL = "https://myanimelist.net/v1/oauth2/authorize";
export const MAL_TOKEN_URL = "https://myanimelist.net/v1/oauth2/token";
export const MAL_API_BASE = "https://api.myanimelist.net/v2";
/** The app's own link scheme (tauri.conf.json), so the original Harbor's `harbor://` isn't taken. */
export const MAL_REDIRECT_URI = "harbor-mac://mal";
export const MAL_DEVELOPER_URL = "https://myanimelist.net/apiconfig";
/**
 * This fork's own MyAnimeList app. Its terms ask that the id not be disclosed, so it is given
 * at build time (VITE_MAL_CLIENT_ID in .env.local) and never kept in the source. Without it
 * MyAnimeList cannot be connected in that build. The app has no secret.
 */
export const MAL_CLIENT_ID =
  (import.meta.env.VITE_MAL_CLIENT_ID as string | undefined)?.trim() ?? "";
