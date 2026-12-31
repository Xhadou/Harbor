import { parseStream } from "./parser";
import type { ParsedStream, Stream } from "./types";

/** A search ranks its list again with every answer that comes: each source is read once, for as long
 *  as the addon's own object for it is held. */
const known = new WeakMap<Stream, ParsedStream>();
const givenAs = new WeakMap<Stream, Stream>();

/** A copy of an addon's source for the merged list, which may gain contributors and `sources`. */
export function mergedFrom(given: Stream, contributors: Stream["contributors"]): Stream {
  const copy = { ...given, contributors };
  givenAs.set(copy, given);
  return copy;
}

/** `parseStream` for a source of the merged list. What it hands out may be changed: the cache marks
 *  and the anime names are written onto it later. */
export function readStream(merged: Stream): ParsedStream {
  const given = givenAs.get(merged) ?? merged;
  let read = known.get(given);
  if (!read) {
    read = parseStream(given);
    known.set(given, read);
  }
  const copy: ParsedStream = {
    ...read,
    audio: { ...read.audio },
    audioLanguages: [...read.audioLanguages],
    cached: { ...read.cached },
    cacheVerified: { ...read.cacheVerified },
    inLibrary: { ...read.inLibrary },
  };
  if (merged.contributors) copy.contributors = merged.contributors;
  if (merged.sources) copy.sources = merged.sources;
  return copy;
}
