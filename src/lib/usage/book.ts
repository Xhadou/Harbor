/** What Harbor fetched and sent, by day, network, kind and title. It stays on this device. The
 * Swift and Android apps keep the same book (UsageBook.swift, UsageBook.kt) and answer the same
 * examples (macos/Harbor/Tests/HarborKitTests/Fixtures/usage.json). A book is never changed in
 * place: every function that writes gives a new one. */

export type UsageNetwork = "wifi" | "mobile";
export const USAGE_KINDS = ["film", "download", "trailer", "live", "other"] as const;
export type UsageKind = (typeof USAGE_KINDS)[number];
export const USAGE_PERIODS = ["today", "month", "all"] as const;
export type UsagePeriod = (typeof USAGE_PERIODS)[number];

/** One sum. `day` is "2026-12-30", or "2026-12" once a year has gone by. */
export type UsageLine = {
  day: string;
  network: UsageNetwork;
  kind: UsageKind;
  title?: string;
  /** Whose watching it was: nobody else is shown the title. */
  profile?: string;
  quality?: string;
  received: number;
  sent: number;
  /** How long of it was played. */
  seconds: number;
};

export type UsageTitle = { name: string; poster?: string };

export type UsageBook = {
  /** The day counting began. */
  since: string;
  lines: UsageLine[];
  titles: Record<string, UsageTitle>;
};

export type UsageSum = {
  received: number;
  sent: number;
  total: number;
  wifi: number;
  mobile: number;
  kinds: Partial<Record<UsageKind, number>>;
};

export type TitleUse = {
  id: string;
  name: string;
  poster?: string;
  /** Of what cost the most. */
  quality: string | null;
  total: number;
  /** Null until enough was played to say. */
  perHour: number | null;
};

export function newBook(since: string): UsageBook {
  return { since, lines: [], titles: {} };
}

const joins = (a: UsageLine, b: UsageLine): boolean =>
  a.day === b.day &&
  a.network === b.network &&
  a.kind === b.kind &&
  a.title === b.title &&
  a.profile === b.profile &&
  a.quality === b.quality;

function joined(lines: UsageLine[], line: UsageLine): UsageLine[] {
  if (!lines.some((held) => joins(held, line))) return [...lines, line];
  return lines.map((held) =>
    joins(held, line)
      ? {
          ...held,
          received: held.received + line.received,
          sent: held.sent + line.sent,
          seconds: held.seconds + line.seconds,
        }
      : held,
  );
}

// MARK: Writing

export function addUse(book: UsageBook, line: UsageLine, named?: UsageTitle): UsageBook {
  if (!(line.received > 0 || line.sent > 0 || line.seconds > 0)) return book;
  return {
    ...book,
    lines: joined(book.lines, line),
    titles: line.title && named ? { ...book.titles, [line.title]: named } : book.titles,
  };
}

/** Days of more than a year ago become months. */
export function foldBook(book: UsageBook, today: string): UsageBook {
  const edge = yearBefore(today);
  const old = (line: UsageLine) => line.day.length === 10 && line.day < edge;
  if (!book.lines.some(old)) return book;
  return {
    ...book,
    lines: book.lines.reduce<UsageLine[]>(
      (lines, line) => joined(lines, old(line) ? { ...line, day: line.day.slice(0, 7) } : line),
      [],
    ),
  };
}

/** A profile that is gone leaves its sums, without whose they were or of what. */
export function forgetProfile(book: UsageBook, profile: string): UsageBook {
  if (!book.lines.some((line) => line.profile === profile)) return book;
  const lines = book.lines.reduce<UsageLine[]>((all, line) => {
    if (line.profile !== profile) return joined(all, line);
    const { profile: _whose, title: _what, quality: _how, ...sum } = line;
    return joined(all, sum);
  }, []);
  const left = new Set(lines.map((line) => line.title));
  return {
    ...book,
    lines,
    titles: Object.fromEntries(Object.entries(book.titles).filter(([id]) => left.has(id))),
  };
}

// MARK: Reading

export function sumOf(book: UsageBook, period: UsagePeriod, today: string): UsageSum {
  const sum: UsageSum = { received: 0, sent: 0, total: 0, wifi: 0, mobile: 0, kinds: {} };
  for (const line of book.lines) {
    if (!falls(line.day, period, today)) continue;
    const n = line.received + line.sent;
    sum.received += line.received;
    sum.sent += line.sent;
    sum.total += n;
    sum[line.network] += n;
    if (n > 0) sum.kinds[line.kind] = (sum.kinds[line.kind] ?? 0) + n;
  }
  return sum;
}

const byId = (a: { id: string }, b: { id: string }) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);

/** What cost the most first, of this profile only. */
export function titlesOf(
  book: UsageBook,
  period: UsagePeriod,
  today: string,
  profile: string,
): TitleUse[] {
  const of = new Map<string, UsageLine[]>();
  for (const line of book.lines) {
    if (line.profile !== profile || !line.title || !falls(line.day, period, today)) continue;
    of.set(line.title, [...(of.get(line.title) ?? []), line]);
  }
  const uses: TitleUse[] = [];
  for (const [id, lines] of of) {
    const total = lines.reduce((n, line) => n + line.received + line.sent, 0);
    const title = book.titles[id];
    if (!(total > 0) || !title) continue;
    const qualities = new Map<string, number>();
    let seconds = 0;
    let fetched = 0;
    for (const line of lines) {
      if (line.quality)
        qualities.set(
          line.quality,
          (qualities.get(line.quality) ?? 0) + line.received + line.sent,
        );
      if (line.kind !== "film") continue;
      seconds += line.seconds;
      fetched += line.received;
    }
    const most = [...qualities].sort(([a, m], [b, n]) => n - m || (a < b ? -1 : 1))[0];
    uses.push({
      id,
      name: title.name,
      ...(title.poster ? { poster: title.poster } : {}),
      quality: most?.[0] ?? null,
      total,
      perHour: seconds >= 300 && fetched > 0 ? Math.round((fetched * 3600) / seconds) : null,
    });
  }
  return uses.sort((a, b) => b.total - a.total || byId(a, b));
}

// MARK: Days

/** The viewer's own day. */
export function dayOf(date: Date): string {
  const two = (n: number) => String(n).padStart(2, "0");
  return `${String(date.getFullYear()).padStart(4, "0")}-${two(date.getMonth() + 1)}-${two(date.getDate())}`;
}

function falls(day: string, period: UsagePeriod, today: string): boolean {
  if (period === "all") return true;
  return period === "today" ? day === today : day.slice(0, 7) === today.slice(0, 7);
}

function yearBefore(day: string): string {
  return String(Number(day.slice(0, 4)) - 1).padStart(4, "0") + day.slice(4);
}

// MARK: Keeping

const DAY = /^\d{4}-\d{2}(-\d{2})?$/;
const amount = (value: unknown): value is number =>
  typeof value === "number" && Number.isFinite(value) && value >= 0;
const maybe = (value: unknown): value is string | undefined | null =>
  value == null || typeof value === "string";

function readLine(raw: unknown): UsageLine | null {
  const line = raw as UsageLine;
  if (!line || typeof line !== "object") return null;
  if (!DAY.test(line.day) || !USAGE_KINDS.includes(line.kind)) return null;
  if (line.network !== "wifi" && line.network !== "mobile") return null;
  if (!amount(line.received) || !amount(line.sent) || !amount(line.seconds)) return null;
  if (!maybe(line.title) || !maybe(line.profile) || !maybe(line.quality)) return null;
  const { day, network, kind, title, profile, quality, received, sent, seconds } = line;
  return {
    day,
    network,
    kind,
    ...(title ? { title } : {}),
    ...(profile ? { profile } : {}),
    ...(quality ? { quality } : {}),
    received,
    sent,
    seconds,
  };
}

/** Null for a damaged book: a new one is begun then. */
export function readBook(text: string): UsageBook | null {
  try {
    const raw = JSON.parse(text) as UsageBook;
    if (!raw || typeof raw !== "object" || !DAY.test(raw.since) || !Array.isArray(raw.lines))
      return null;
    const lines = raw.lines.map(readLine);
    if (lines.includes(null)) return null;
    const titles: Record<string, UsageTitle> = {};
    for (const [id, title] of Object.entries(raw.titles ?? {})) {
      if (typeof title?.name !== "string") return null;
      titles[id] = {
        name: title.name,
        ...(typeof title.poster === "string" ? { poster: title.poster } : {}),
      };
    }
    return { since: raw.since, lines: lines as UsageLine[], titles };
  } catch {
    return null;
  }
}
