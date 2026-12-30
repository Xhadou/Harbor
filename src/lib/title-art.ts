import { HARBOR_API_BASE } from "@/lib/config/endpoints";

const ART = `${HARBOR_API_BASE}/titles/art/`;
const METAHUB =
  /^https?:\/\/(?:images|live)\.metahub\.space\/(poster|background|logo)\/\w+\/(tt\d+)\/img/i;

const nowhere = new Set<string>();

/** Where Harbor has the picture metahub doesn't give; null when there is nowhere left to ask. */
export function titleArtAfter(url: string): string | null {
  const [, kind, id] = METAHUB.exec(url) ?? [];
  if (!kind) return null;
  const art = `${ART}${kind.toLowerCase()}/${id}`;
  return nowhere.has(art) ? null : art;
}

function onPictureFailed(event: Event): void {
  const img = event.target;
  if (!(img instanceof HTMLImageElement)) return;
  if (img.src.startsWith(ART)) {
    nowhere.add(img.src);
    return;
  }
  const next = titleArtAfter(img.src);
  if (!next) return;
  // The place that shows the picture hears of a failure only when this one fails too.
  event.stopImmediatePropagation();
  img.src = next;
}

/** Metahub's pictures are drawn in a hundred places, so its failures are caught in one. */
export function startTitleArt(): void {
  window.addEventListener("error", onPictureFailed, true);
}
