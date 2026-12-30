import type { PipelineResult } from "./pipeline";
import type { ScoredStream } from "./types";

/** An entry that only opens a web page has no file behind it, whatever its text says of one. */
export function opensPage(s: Pick<ScoredStream, "url" | "infoHash" | "externalUrl">): boolean {
  return !s.url && !s.infoHash && !!s.externalUrl;
}

/** What a child is offered: nobody sends one out of Harbor to a page. */
export function withoutPages(result: PipelineResult): PipelineResult {
  const { picker } = result;
  if (!picker.all.some(opensPage)) return result;
  const all = picker.all.filter((s) => !opensPage(s));
  const byTier: typeof picker.byTier = {};
  for (const s of all) byTier[s.tier] ??= s;
  const primary = picker.primary && !opensPage(picker.primary) ? picker.primary : (all[0] ?? null);
  return { ...result, picker: { ...picker, all, byTier, primary } };
}
