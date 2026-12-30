import { isTitleService, titlesDoor } from "@/lib/title-service";

const METAHUB =
  /^https?:\/\/(?:images|live)\.metahub\.space\/(poster|background|logo)\/\w+\/(tt\d+)\/img/i;

const nowhere = new Set<string>();

/** Where Harbor has the picture metahub doesn't give; null when there is nowhere left to ask. */
export function titleArtAfter(url: string): string | null {
  const [, kind, id] = METAHUB.exec(url) ?? [];
  if (!kind) return null;
  const art = `${kind.toLowerCase()}/${id}`;
  return nowhere.has(art) ? null : `${titlesDoor()}/art/${art}`;
}

function onPictureFailed(event: Event): void {
  const img = event.target;
  if (!(img instanceof HTMLImageElement)) return;
  if (isTitleService(img.src)) {
    nowhere.add(img.src.split("/").slice(-2).join("/"));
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
