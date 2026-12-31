// A start that gave up waiting for the server begins at 0. Until the server's place is known
// and reached, or the film has plainly been watched from the start, nothing is saved over it.
const WATCHED_FROM_START_MS = 5 * 60_000;
const REACHED_MARGIN_MS = 60_000;

type Hold = { placeMs: number | null };

const holds = new Map<string, Hold>();

const holdKey = (id: string, season?: number, episode?: number) =>
  `${id}|${season ?? ""}|${episode ?? ""}`;

/** Returns what to call with the server's late answer; 0 means it holds no place. */
export function holdResume(id: string, season?: number, episode?: number) {
  const key = holdKey(id, season, episode);
  const hold: Hold = { placeMs: null };
  holds.set(key, hold);
  return (placeMs: number): void => {
    if (holds.get(key) !== hold) return;
    if (placeMs > 0) hold.placeMs = placeMs;
    else holds.delete(key);
  };
}

export function releaseResume(id: string, season?: number, episode?: number): void {
  holds.delete(holdKey(id, season, episode));
}

export function resumeHeld(
  id: string,
  season: number | undefined,
  episode: number | undefined,
  positionMs: number,
): boolean {
  const key = holdKey(id, season, episode);
  const hold = holds.get(key);
  if (!hold) return false;
  const reached = hold.placeMs !== null && positionMs >= hold.placeMs - REACHED_MARGIN_MS;
  if (!reached && positionMs < WATCHED_FROM_START_MS) return true;
  holds.delete(key);
  return false;
}
