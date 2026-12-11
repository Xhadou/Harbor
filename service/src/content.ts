import { json } from "./util";

/**
 * Files the apps read at launch. Edit and redeploy to publish news; an inactive announcement
 * and an empty logo map show nothing.
 */
export const ANNOUNCEMENT = { id: "none", active: false };
export const CURATED_LOGOS = { logos: {} as Record<string, string> };

export function content(path: string): Response | null {
  if (path === "/announcements.json") return withCache(json(ANNOUNCEMENT));
  if (path === "/curated-logos.json") return withCache(json(CURATED_LOGOS));
  return null;
}

function withCache(response: Response): Response {
  response.headers.set("Cache-Control", "public, max-age=3600");
  return response;
}
