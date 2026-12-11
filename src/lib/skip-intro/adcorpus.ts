import type { SkipSegment } from "./types";

// The shared ad-segment list came from a Harbor service that no longer runs. No segments are known,
// as when that list could not be fetched.
export async function fetchAdSegments(
  _content: string,
  _source: string,
  _fresh = false,
): Promise<SkipSegment[]> {
  return [];
}
