import { socialPost } from "./client";
import type { CwCard } from "@/lib/continue-watching";
import type { WatchEvent } from "@/lib/watch-events";
import { reachedWatched } from "@/lib/watched-threshold";

export type ActivityKind = "watched" | "finished";

export type ActivityFeedItem = {
  kind: ActivityKind;
  metaId: string;
  mediaType: "movie" | "series" | "anime" | "manga";
  title: string;
  poster?: string;
  subtitle?: string;
  at: number;
};

const MAX = 30;

function withAnime(id: string, type: "movie" | "series"): "movie" | "series" | "anime" {
  return /^(kitsu|mal|anilist|anidb):/i.test(id) ? "anime" : type;
}

export function buildActivityFeed(input: {
  cw: CwCard[];
  watchEvents?: WatchEvent[];
}): ActivityFeedItem[] {
  const items: ActivityFeedItem[] = [];

  for (const w of input.watchEvents ?? []) {
    items.push({
      kind: "finished",
      metaId: w.id,
      mediaType: withAnime(w.id, w.type),
      title: w.name,
      poster: w.poster,
      subtitle:
        w.type === "series" && w.season && w.episode ? `S${w.season} E${w.episode}` : undefined,
      at: w.at,
    });
  }

  for (const c of input.cw) {
    if (!(c.progress > 0)) continue;
    const finished = reachedWatched(c.id, c.progress, 1, 90);
    const sub =
      c.type === "series" && c.season && c.episode ? `S${c.season} E${c.episode}` : undefined;
    items.push({
      kind: finished ? "finished" : "watched",
      metaId: c.id,
      mediaType: withAnime(c.id, c.type),
      title: c.name,
      poster: c.poster,
      subtitle: sub,
      at: c.at,
    });
  }

  const byKey = new Map<string, ActivityFeedItem>();
  for (const it of items) {
    if (!it.metaId || !it.title) continue;
    const key = `${it.kind}:${it.metaId}`;
    const prev = byKey.get(key);
    if (!prev || it.at > prev.at) byKey.set(key, it);
  }
  return [...byKey.values()].sort((a, b) => b.at - a.at).slice(0, MAX);
}

export function sameFeed(a: ActivityFeedItem[], b: ActivityFeedItem[]): boolean {
  if (a.length !== b.length) return false;
  for (let i = 0; i < a.length; i++) {
    if (a[i].kind !== b[i].kind || a[i].metaId !== b[i].metaId) return false;
  }
  return true;
}

export async function pushActivity(items: ActivityFeedItem[]): Promise<void> {
  await socialPost("/social/activity", { items });
}
