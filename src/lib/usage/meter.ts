import {
  addUse,
  dayOf,
  foldBook,
  forgetProfile,
  newBook,
  readBook,
  type UsageBook,
  type UsageKind,
  type UsageTitle,
} from "./book";
import type { WindowUse } from "./counted";

/** Whose data it is. */
export type UseOwner = {
  kind: UsageKind;
  title: string;
  named: UsageTitle;
  profile?: string;
  quality?: string;
};

export type NativeUse = WindowUse & { of: string | null };
export type TorrentTraffic = { infoHash: string; received: number; sent: number };
export type TorrentBase = Record<string, { received: number; sent: number }>;

/** What is open in the player. */
export type Playing = UseOwner & { kind: "film" | "live"; torrent?: string | null };

/** Everything the meter asks of the program. */
export type UsageSource = {
  read(): Promise<string | null>;
  write(text: string): Promise<void>;
  /** What the native side and the window counted since the last time. */
  native(): Promise<NativeUse[]>;
  window(): WindowUse[];
  /** Sums since the program started. */
  torrents(): Promise<TorrentTraffic[]>;
  download(id: string): UseOwner | null;
  torrentDownload(infoHash: string): UseOwner | null;
  /** Up to where the torrents were counted: a page that is loaded again goes on from there. */
  torrentBase(): TorrentBase;
  keepTorrentBase(base: TorrentBase): void;
  now(): Date;
};

/** What still comes in right after the player closed was for what it played. */
const TAIL_MS = 60_000;

/** What a request itself weighs belongs to what it fetched: "sent" is what peers were given. */
const whole = <T extends WindowUse>(use: T): T => ({
  ...use,
  received: use.received + use.sent,
  sent: 0,
});

/** Puts what was counted into the book: which title, whose, on which day. */
export class UsageMeter {
  private source: UsageSource;
  private held: UsageBook | null = null;
  private changed = false;
  private playing: Playing | null = null;
  private last: { was: Playing; until: number } | null = null;
  private seconds = 0;
  private owners = new Map<string, UseOwner>();
  private turn: Promise<unknown> = Promise.resolve();
  private listeners = new Set<() => void>();

  constructor(source: UsageSource) {
    this.source = source;
  }

  /** Null until the file was read. */
  get book(): UsageBook | null {
    return this.held;
  }

  subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  /** What came until now was for what played before. */
  setPlaying(next: Playing | null): void {
    if (same(this.playing, next)) return;
    void this.settle().catch(() => {});
    if (this.playing) {
      this.last = { was: this.playing, until: this.source.now().getTime() + TAIL_MS };
    }
    this.playing = next;
  }

  /** So many seconds of what is open were played. */
  played(seconds: number): void {
    if (this.playing && seconds > 0) this.seconds += seconds;
  }

  /** Asks everybody what they counted and writes it into the book. */
  settle(): Promise<void> {
    const now = this.source.now();
    const owner =
      this.playing ?? (this.last && now.getTime() < this.last.until ? this.last.was : null);
    const seconds = this.seconds;
    this.seconds = 0;
    return this.inTurn(async () => {
      let book: UsageBook;
      try {
        book = await this.open(now);
      } catch (error) {
        this.seconds += seconds;
        throw error;
      }
      // Asked for only now that there is a book to write it into: asking empties the sums.
      const [native, torrents] = await Promise.all([
        this.source.native().catch(() => []),
        this.source.torrents().catch(() => []),
      ]);
      const day = dayOf(now);
      let next = foldBook(book, day);
      const add = (use: WindowUse, whose: UseOwner | null, kind = whose?.kind ?? use.kind) => {
        next = addUse(
          next,
          {
            day,
            network: "wifi",
            kind,
            received: use.received,
            sent: use.sent,
            seconds: 0,
            ...(whose ? marks(whose) : {}),
          },
          whose?.named,
        );
      };
      for (const all of native) {
        const use = whole(all);
        if (use.kind === "film") add(use, owner);
        else if (use.kind === "download" && use.of) add(use, this.source.download(use.of));
        else add(use, null);
      }
      for (const use of this.source.window()) add(whole(use), use.kind === "film" ? owner : null);
      for (const use of this.fresh(torrents)) add(use, this.torrentOwner(use.infoHash, owner));
      if (owner && seconds > 0) {
        next = addUse(
          next,
          {
            day,
            network: "wifi",
            kind: owner.kind,
            received: 0,
            sent: 0,
            seconds: Math.round(seconds),
            ...marks(owner),
          },
          owner.named,
        );
      }
      this.replace(next);
    });
  }

  /** Writes the book when something changed since the last time. */
  save(): Promise<void> {
    return this.inTurn(async () => {
      if (!this.changed || !this.held) return;
      const text = JSON.stringify(this.held);
      this.changed = false;
      try {
        await this.source.write(text);
      } catch (error) {
        this.changed = true;
        throw error;
      }
    });
  }

  /** From zero, without what was counted and not written down yet. */
  async reset(): Promise<void> {
    await this.settle();
    await this.inTurn(async () => this.replace(newBook(dayOf(this.source.now()))));
    await this.save();
  }

  async forget(profile: string): Promise<void> {
    await this.settle();
    await this.inTurn(async () => {
      if (this.held) this.replace(forgetProfile(this.held, profile));
      for (const [hash, owner] of this.owners)
        if (owner.profile === profile) this.owners.delete(hash);
      if (this.last?.was.profile === profile) this.last = null;
    });
    await this.save();
  }

  private inTurn<T>(work: () => Promise<T>): Promise<T> {
    const done = this.turn.then(work, work);
    this.turn = done.catch(() => {});
    return done;
  }

  /** Throws when the file is there and can't be read now: it isn't written over then. */
  private async open(now: Date): Promise<UsageBook> {
    if (this.held) return this.held;
    const text = await this.source.read();
    const book = (text === null ? null : readBook(text)) ?? newBook(dayOf(now));
    this.changed = true;
    this.held = book;
    return book;
  }

  private replace(next: UsageBook): void {
    if (next === this.held) return;
    this.held = next;
    this.changed = true;
    this.listeners.forEach((listener) => listener());
  }

  private fresh(all: TorrentTraffic[]): (WindowUse & { infoHash: string })[] {
    const base = this.source.torrentBase();
    const next = { ...base };
    const uses: (WindowUse & { infoHash: string })[] = [];
    for (const { infoHash, received, sent } of all) {
      const hash = infoHash.toLowerCase();
      // Lower than last time: the program was started again since.
      const seen = base[hash];
      const from =
        seen && received >= seen.received && sent >= seen.sent ? seen : { received: 0, sent: 0 };
      next[hash] = { received, sent };
      if (received > from.received || sent > from.sent) {
        uses.push({
          infoHash: hash,
          kind: "film",
          received: received - from.received,
          sent: sent - from.sent,
        });
      }
    }
    if (uses.length > 0) this.source.keepTorrentBase(next);
    return uses;
  }

  /** Who plays it, or else saves it, or else had it last: a torrent goes on sending. */
  private torrentOwner(hash: string, player: UseOwner | null): UseOwner | null {
    const plays = (player as Playing | null)?.torrent?.toLowerCase() === hash ? player : null;
    const owner = plays ?? this.source.torrentDownload(hash) ?? this.owners.get(hash) ?? null;
    if (owner) this.owners.set(hash, owner);
    return owner;
  }
}

function marks(owner: UseOwner) {
  return {
    title: owner.title,
    ...(owner.profile ? { profile: owner.profile } : {}),
    ...(owner.quality ? { quality: owner.quality } : {}),
  };
}

function same(a: Playing | null, b: Playing | null): boolean {
  return (
    a === b ||
    (!!a &&
      !!b &&
      a.kind === b.kind &&
      a.title === b.title &&
      a.profile === b.profile &&
      a.quality === b.quality &&
      a.torrent === b.torrent)
  );
}
