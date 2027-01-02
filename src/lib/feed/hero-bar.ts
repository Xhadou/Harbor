// What is good enough to stand large on Home: something well thought of, that can be watched at
// home in a proper copy today. A film still in cinemas has only recordings of the screen.
// HeroBar.swift on the Mac.

import type { Meta } from "@/lib/cinemeta";

// TV genres that are never featured, by TMDB's and Cinemeta's names for them.
const NEVER = new Set(["News", "Reality", "Soap", "Talk", "Reality-TV", "Talk-Show"]);
const SCORE = 6.5;
const VOTES = 100;
const SHOW_VOTES = 50;
const NEW_VOTES = 20;
// A series this young has not been voted on much yet.
const NEW_DAYS = 90;
// A film this long out is at home, whether or not TMDB says when it got there.
const LONG_OUT = 180;
// How far down a list a title is looked for, and how many of those are asked about.
const DEEP = 20;
const ASKED = 10;
const DAY = 86_400_000;

export type HeroAsk = {
  now: number;
  // A film's release dates by TMDB's number, from every country. Types 4 and 5 are online and disc.
  releases: (number: string) => Promise<Array<{ type: number; release_date: string }>>;
  movieId: (imdb: string) => Promise<number | null>;
};

const utcDate = (ms: number) => new Date(ms).toISOString().slice(0, 10);
const daysAgo = (ask: HeroAsk, days: number) => utcDate(ask.now - days * DAY);
const rating = (m: Meta) => (m.imdbRating ? Number(m.imdbRating) : null);
const barred = (m: Meta) => m.genres?.some((g) => NEVER.has(g)) ?? false;

function wellThoughtOf(m: Meta, ask: HeroAsk): boolean {
  const date = m.releaseDate;
  if (!date || date > utcDate(ask.now) || barred(m) || (rating(m) ?? 0) < SCORE) return false;
  const votes = m.voteCount ?? 0;
  if (m.type === "movie") return votes >= VOTES;
  return votes >= (date >= daysAgo(ask, NEW_DAYS) ? NEW_VOTES : SHOW_VOTES);
}

// A list that starts somewhere else each day.
function todays<T>(list: T[], now: number): T[] {
  if (list.length === 0) return list;
  const at = Math.floor(now / DAY) % list.length;
  return [...list.slice(at), ...list.slice(0, at)];
}

async function atHome(number: string, ask: HeroAsk): Promise<boolean> {
  const today = utcDate(ask.now);
  const dates = await ask.releases(number).catch(() => []);
  return dates.some((r) => (r.type === 4 || r.type === 5) && r.release_date.slice(0, 10) <= today);
}

async function kept(list: Meta[], may: (m: Meta) => Promise<boolean>): Promise<Meta[]> {
  const passes = await Promise.all(list.map(may));
  return list.filter((_, i) => passes[i]);
}

// The titles of a TMDB list that may stand large, in today's order.
export function heroWorthy(list: Meta[], ask: HeroAsk): Promise<Meta[]> {
  const fit = list.filter((m) => wellThoughtOf(m, ask)).slice(0, DEEP);
  return kept(todays(fit, ask.now).slice(0, ASKED), async (m) => {
    if (m.type !== "movie" || (m.releaseDate ?? "") <= daysAgo(ask, LONG_OUT)) return true;
    return atHome(m.id.split(":").pop() ?? "", ask);
  });
}

// The same bar for a list that says neither votes nor, always, a day (Loaf's own top lists).
export function heroWatchable(list: Meta[], ask: HeroAsk): Promise<Meta[]> {
  return kept(list.slice(0, DEEP), async (m) => {
    const score = rating(m);
    if ((score !== null && score < SCORE) || barred(m)) return false;
    if (m.type !== "movie") return true;
    const day = m.releaseDate?.slice(0, 10);
    const year = Number(m.releaseInfo?.slice(0, 4));
    if (day && day <= daysAgo(ask, LONG_OUT)) return true;
    if (!day && year && year < new Date(ask.now).getUTCFullYear()) return true;
    const number = m.id.startsWith("tmdb:")
      ? m.id.split(":").pop()
      : await ask.movieId(m.id).catch(() => null);
    return number ? atHome(String(number), ask) : false;
  });
}

// The first title of each list, then each list's next, until there are enough.
export function heroTurns(lists: Meta[][], most: number): Meta[] {
  const seen = new Set<string>();
  const left = lists.map((l) => [...l]);
  const out: Meta[] = [];
  while (out.length < most && left.some((l) => l.length > 0)) {
    for (const list of left) {
      if (out.length >= most) break;
      for (let m = list.shift(); m; m = list.shift()) {
        if (seen.has(m.id)) continue;
        seen.add(m.id);
        out.push(m);
        break;
      }
    }
  }
  return out;
}
