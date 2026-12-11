import { APP_VERSION } from "@/lib/build-info";

export const SIMKL_API_BASE = "https://api.simkl.com";
/** This fork's own Simkl app (AUTH V2; the TV's Trackers.kt has the same). It has no secret. */
export const SIMKL_CLIENT_ID =
  (import.meta.env.VITE_SIMKL_CLIENT_ID as string | undefined) ||
  "ab7b56df643be93916033e3d14b8a18ef4a1615fbce7d6fa114382536e46215c";
export const SIMKL_VERIFY_URL = "https://simkl.com/pin";
export const WATCHED_RATIO = 0.85;
export const SIMKL_WATCHED_RATIO = 0.9;
export const SIMKL_APP_NAME = "harbor";
export const SIMKL_APP_VERSION = APP_VERSION;
export const SIMKL_USER_AGENT = `Harbor/${APP_VERSION}`;
