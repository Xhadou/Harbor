export type EpisodeReleaseCountdown =
  | { kind: "days"; days: number }
  | { kind: "time"; days: number; hours: number; minutes: number };

/**
 * Providers often write a day alone as midnight UTC. Neither that placeholder nor a time without
 * its zone says more than the day.
 */
export function isExactRelease(value: string): boolean {
  return (
    /T\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:\d{2})$/i.test(value) &&
    !/T00:00(?::00(?:\.0+)?)?Z$/i.test(value)
  );
}

/** The moment it is out, NaN where none is known. A day alone begins at midnight here. */
export function releaseInstant(value: string | null | undefined): number {
  if (!value) return NaN;
  const at = Date.parse(value);
  const day = /^(\d{4})-(\d{2})-(\d{2})(?:$|T)/.exec(value);
  if (!Number.isFinite(at) || !day || isExactRelease(value)) return at;
  return new Date(Number(day[1]), Number(day[2]) - 1, Number(day[3])).getTime();
}

export function episodeReleaseCountdown(
  value: string | null | undefined,
  now = Date.now(),
): EpisodeReleaseCountdown | null {
  if (!value || !Number.isFinite(now)) return null;
  const match = /^(\d{4})-(\d{2})-(\d{2})(?:$|T)/.exec(value);
  if (!match) return null;
  const year = Number(match[1]);
  const month = Number(match[2]) - 1;
  const day = Number(match[3]);
  const calendarDate = new Date(Date.UTC(year, month, day));
  if (
    calendarDate.getUTCFullYear() !== year ||
    calendarDate.getUTCMonth() !== month ||
    calendarDate.getUTCDate() !== day
  )
    return null;

  if (isExactRelease(value)) {
    const remaining = Date.parse(value) - now;
    if (!Number.isFinite(remaining) || remaining <= 0) return null;
    const totalMinutes = Math.ceil(remaining / 60000);
    return {
      kind: "time",
      days: Math.floor(totalMinutes / 1440),
      hours: Math.floor((totalMinutes % 1440) / 60),
      minutes: totalMinutes % 60,
    };
  }
  if (value.length !== 10 && !Number.isFinite(Date.parse(value))) return null;
  const today = new Date(now);
  const days = Math.round(
    (calendarDate.getTime() - Date.UTC(today.getFullYear(), today.getMonth(), today.getDate())) /
      86400000,
  );
  return days > 0 ? { kind: "days", days } : null;
}
