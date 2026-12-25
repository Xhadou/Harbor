import { subscribeAuthor } from "@/lib/theme-auth";
import { syncIdFor } from "./id-map";
import { byteLength, sectionLimit } from "./limits";
import { readLocalRoster } from "./roster-store";
import { markSectionDirty } from "./scheduler";
import { docKey, isStructurallyEmpty } from "./sections";
import { getSyncStatus, setNotSyncing, subscribeSyncStatus } from "./status";
import type { SectionAdapter, SectionKey } from "./types";
import {
  fromBase64,
  isSealedVault,
  onVaultKeyChanged,
  openVault,
  sealVault,
  toBase64,
} from "./vault-crypto";
import { usableVaultKey, vaultAccountId } from "./vault-keys";

/**
 * A section the sync server stores but cannot read: what travels is this device's stores
 * sealed with the account's vault key (vault-crypto.ts). The engine only ever sees
 * ciphertext, so the merging a plain section does in its adapter happens here instead,
 * after opening:
 *
 *  - what arrives is kept as it came (the inbox) until this device can open it. A new
 *    device pulls before it has the key, and dropping the document then would leave it
 *    without the data for good, since the engine has already recorded the revision;
 *  - once opened it is merged into the local stores, never copied over them;
 *  - the local stores are resealed and queued whenever they differ from the last seal.
 */
export type SealedSpec = {
  section: SectionKey;
  /** One document for the whole account instead of one per profile. */
  account?: boolean;
  /**
   * What this device holds. Structurally empty means there is nothing to seal. `before` is the
   * document it last sealed or opened, which this one replaces.
   */
  readPlain: (profileId: string, before?: unknown) => unknown;
  /**
   * Merges what another device sealed into this device's stores. `seen` is what the server
   * held before this, for a `threeWay` section that has it; return false when nothing could be
   * applied yet, so `payload` is not counted as seen.
   */
  applyPlain: (profileId: string, payload: unknown, seen?: unknown) => void | boolean;
  /**
   * Keep the last document the server is known to have held, to tell a change made on
   * another device from one made here. Never a seal the server has not accepted.
   */
  threeWay?: boolean;
  /** Gzip before sealing, for the stores that grow (watched marks run to thousands of keys). */
  compress?: boolean;
  /** Storage key prefix of the last seal; set only to keep one an older build wrote. */
  cachePrefix?: string;
  /** What the seal is bound to; set only to keep opening what an older build sealed. */
  context?: (accountId: string, syncId: string) => string;
  /**
   * What is left of `plain` once its oldest entries are dropped until `sizeOf` (the sealed
   * size) is within `budget`, or null when nothing fits. Without it, a document over the
   * section limit is kept back whole.
   */
  fit?: (
    plain: unknown,
    budget: number,
    sizeOf: (plain: unknown) => Promise<number>,
  ) => Promise<{ payload: unknown; dropped: number } | null>;
};

export type SealedSection = {
  adapter: SectionAdapter;
  /** Reseal when the local stores changed. `profileId` omitted: every profile. */
  schedule: (profileId?: string, delayMs?: number) => void;
  /** Runs a reseal that is waiting now, and waits for it. */
  sealNow: () => Promise<void>;
  /** Cancels a reseal that is waiting. */
  stop: () => void;
  refresh: (profileId: string) => Promise<void>;
  openInbox: (profileId: string) => Promise<void>;
  /** The document last sealed or opened here; null without one, or while a newer one waits. */
  peek: (profileId: string) => Promise<unknown>;
};

const ACCOUNT_ID = "account";
/** What a seal aims for: 5% under the server's limit, as the TV does. */
const BUDGET_SHARE = 0.95;
const all: Array<{ spec: SealedSpec; handle: SealedSection }> = [];

/** Key order must not decide whether two payloads are the same. */
function stable(value: unknown): string {
  return JSON.stringify(value, (_k, v: unknown) => {
    if (!v || typeof v !== "object" || Array.isArray(v)) return v;
    const sorted: Record<string, unknown> = {};
    for (const key of Object.keys(v as object).sort()) {
      sorted[key] = (v as Record<string, unknown>)[key];
    }
    return sorted;
  });
}

type Packed = { z: string };

function isPacked(value: unknown): value is Packed {
  return !!value && typeof value === "object" && typeof (value as Packed).z === "string";
}

/** Falls back to the payload as it is where the platform has no CompressionStream. */
async function pack(payload: unknown): Promise<unknown> {
  if (typeof CompressionStream === "undefined") return payload;
  const stream = new Blob([JSON.stringify(payload)])
    .stream()
    .pipeThrough(new CompressionStream("gzip"));
  return { z: toBase64(new Uint8Array(await new Response(stream).arrayBuffer())) } as Packed;
}

async function unpack(payload: unknown): Promise<unknown> {
  if (!isPacked(payload)) return payload;
  try {
    const stream = new Blob([fromBase64(payload.z)])
      .stream()
      .pipeThrough(new DecompressionStream("gzip"));
    return JSON.parse(await new Response(stream).text()) as unknown;
  } catch {
    return null;
  }
}

export function sealedCachePrefix(section: SectionKey): string {
  return `harbor.sync.sealed.${section}.`;
}

export function sealedInboxPrefix(section: SectionKey): string {
  return `harbor.sync.sealed-in.${section}.`;
}

export function makeSealedSection(spec: SealedSpec): SealedSection {
  const cachePrefix = spec.cachePrefix ?? sealedCachePrefix(spec.section);
  const inboxPrefix = sealedInboxPrefix(spec.section);
  const seenPrefix = `harbor.sync.sealed-seen.${spec.section}.`;
  const slot = (profileId: string) => (spec.account ? ACCOUNT_ID : profileId);
  const ids = () => (spec.account ? [""] : readLocalRoster().map((p) => p.id));

  const readStored = (prefix: string, profileId: string) => {
    try {
      const raw = localStorage.getItem(prefix + slot(profileId));
      const parsed = raw ? (JSON.parse(raw) as unknown) : null;
      return isSealedVault(parsed) ? parsed : null;
    } catch {
      return null;
    }
  };

  const contextFor = (profileId: string): string | null => {
    const account = vaultAccountId();
    const syncId = spec.account ? ACCOUNT_ID : syncIdFor(profileId);
    if (!account || !syncId) return null;
    return spec.context ? spec.context(account, syncId) : `${account}|${syncId}|${spec.section}`;
  };

  const confirm = (profileId: string, sealed: unknown) => {
    if (!spec.threeWay || !isSealedVault(sealed)) return;
    try {
      localStorage.setItem(seenPrefix + slot(profileId), JSON.stringify(sealed));
    } catch {
      /* without it, only what this device does not have is taken */
    }
  };

  // One at a time per document: a reseal racing an open would seal the stores from before
  // the merge and queue that.
  const chains = new Map<string, Promise<void>>();
  const inOrder = (profileId: string, work: () => Promise<void>): Promise<void> => {
    const id = slot(profileId);
    const next = (chains.get(id) ?? Promise.resolve()).then(work, work);
    chains.set(
      id,
      next.catch(() => {}),
    );
    return next;
  };

  const refresh = (profileId: string) =>
    inOrder(profileId, async () => {
      const key = await usableVaultKey();
      const context = contextFor(profileId);
      if (!key || !context) return;
      // What arrived first: sealing over it would send the server a copy without it.
      if (readStored(inboxPrefix, profileId)) return;
      const cached = readStored(cachePrefix, profileId);
      const before = cached ? await unpack(await openVault(key, context, cached)) : null;
      const plain = spec.readPlain(profileId, before ?? undefined);
      if (isStructurallyEmpty(plain)) return;
      const beforeKey = before != null ? stable(before) : null;
      if (beforeKey !== null && beforeKey === stable(plain)) return;
      const seal = async (payload: unknown) =>
        sealVault(key, context, spec.compress ? await pack(payload) : payload);
      const sizeOf = async (payload: unknown) => byteLength(JSON.stringify(await seal(payload)));
      const budget = Math.floor(sectionLimit(spec.section) * BUDGET_SHARE);
      // The engine marks a document the server refuses under this same key, so one document
      // that is both trimmed here and refused there is counted once.
      const status = docKey(spec.section, syncIdFor(profileId) ?? "");
      let sealed = await seal(plain);
      if (byteLength(JSON.stringify(sealed)) > budget) {
        // The server refuses the whole document, so the oldest history stays behind.
        const fit = spec.fit ? await spec.fit(plain, budget, sizeOf) : null;
        setNotSyncing(status, true);
        if (!fit) return;
        if (beforeKey !== null && beforeKey === stable(fit.payload)) return;
        sealed = await seal(fit.payload);
      } else {
        setNotSyncing(status, false);
      }
      try {
        localStorage.setItem(cachePrefix + slot(profileId), JSON.stringify(sealed));
      } catch {
        return;
      }
      markSectionDirty(spec.section, spec.account ? undefined : profileId);
    });

  const openInbox = (profileId: string) =>
    inOrder(profileId, async () => {
      const waiting = readStored(inboxPrefix, profileId);
      if (!waiting) return;
      const key = await usableVaultKey();
      const context = contextFor(profileId);
      if (!key || !context) return;
      const payload = await unpack(await openVault(key, context, waiting));
      localStorage.removeItem(inboxPrefix + slot(profileId));
      // Sealed under a key this account no longer uses: nothing to take from it.
      if (payload == null) return;
      const before = spec.threeWay ? readStored(seenPrefix, profileId) : null;
      const seen = before ? await unpack(await openVault(key, context, before)) : null;
      if (spec.applyPlain(profileId, payload, seen ?? undefined) !== false) {
        confirm(profileId, waiting);
      }
      // The server holds this exact document, so it is what the next reseal compares to.
      try {
        localStorage.setItem(cachePrefix + slot(profileId), JSON.stringify(waiting));
      } catch {
        /* the next reseal sends a fresh one */
      }
    }).then(() => refresh(profileId));

  const peek = async (profileId: string) => {
    let doc: unknown = null;
    await inOrder(profileId, async () => {
      const cached = readStored(cachePrefix, profileId);
      if (!cached || readStored(inboxPrefix, profileId)) return;
      const key = await usableVaultKey();
      const context = contextFor(profileId);
      if (key && context) doc = await unpack(await openVault(key, context, cached));
    });
    return doc;
  };

  // Sealing reads stores, serialises, compresses and encrypts the whole document: let the
  // browser pick a quiet moment (after five seconds at the latest) rather than a busy one.
  // Returns what cancels it.
  const whenIdle = (run: () => void): (() => void) => {
    if (typeof requestIdleCallback === "function") {
      const handle = requestIdleCallback(run, { timeout: 5000 });
      return () => cancelIdleCallback(handle);
    }
    const handle = setTimeout(run, 0);
    return () => clearTimeout(handle);
  };

  let timer: ReturnType<typeof setTimeout> | null = null;
  let cancelIdle: (() => void) | null = null;
  const due = new Set<string>();
  let dueAll = false;

  // What is due is read when the idle moment comes, so a change made while one is waiting
  // joins it instead of queueing a second.
  const runDue = async () => {
    cancelIdle = null;
    const list = dueAll ? ids() : [...due];
    dueAll = false;
    due.clear();
    await Promise.allSettled(list.map(refresh));
  };

  const schedule = (profileId?: string, delayMs = 1500) => {
    if (profileId === undefined) dueAll = true;
    else due.add(profileId);
    if (cancelIdle) return;
    if (timer) clearTimeout(timer);
    timer = setTimeout(() => {
      timer = null;
      cancelIdle = whenIdle(runDue);
    }, delayMs);
  };

  const cancelWait = () => {
    if (timer) clearTimeout(timer);
    timer = null;
    cancelIdle?.();
    cancelIdle = null;
  };

  const sealNow = async () => {
    cancelWait();
    await runDue();
    // One that had started already.
    await Promise.allSettled(chains.values());
  };

  /** Drops what is waiting: the sync stopped, so nothing should be sealed for it. */
  const stop = () => {
    cancelWait();
    dueAll = false;
    due.clear();
  };

  const adapter: SectionAdapter = {
    read: (profileId) => readStored(cachePrefix, profileId),
    write: (profileId, value) => {
      if (!isSealedVault(value)) return true;
      // Every pull hands over the whole account again. The document this device sealed or
      // last opened needs no second opening.
      const known = readStored(cachePrefix, profileId);
      if (known && known.iv === value.iv && known.ct === value.ct) {
        confirm(profileId, value);
        return true;
      }
      try {
        localStorage.setItem(inboxPrefix + slot(profileId), JSON.stringify(value));
      } catch {
        // Not kept, so not applied: withhold the revision and let the next pull retry.
        return false;
      }
      void openInbox(profileId);
      return true;
    },
    accepted: confirm,
  };

  const handle: SealedSection = { adapter, schedule, sealNow, stop, refresh, openInbox, peek };
  all.push({ spec, handle });
  return handle;
}

/** Opens what is waiting and reseals, for every sealed section. */
export function settleSealedSections(): void {
  for (const { spec, handle } of all) {
    const ids = spec.account ? [""] : readLocalRoster().map((p) => p.id);
    for (const id of ids) void handle.openInbox(id);
    handle.schedule();
  }
}

/** Seals every change still waiting for its quiet moment, for an app that is about to end. */
export async function sealWaiting(): Promise<void> {
  await Promise.allSettled(all.map(({ handle }) => handle.sealNow()));
}

/**
 * Everything that can make a waiting document openable or a seal stale without a store
 * changing: the key arriving, the Harbor sign-in changing, a pull bringing profiles and
 * the syncIds the seals are bound to. Returns a stop.
 */
export function startSealedTriggers(): () => void {
  let lastPullAt = getSyncStatus().lastPullAt;
  const offStatus = subscribeSyncStatus(() => {
    const at = getSyncStatus().lastPullAt;
    if (at === lastPullAt) return;
    lastPullAt = at;
    settleSealedSections();
  });
  const offKey = onVaultKeyChanged(settleSealedSections);
  const offAuthor = subscribeAuthor(settleSealedSections);
  settleSealedSections();
  return () => {
    offStatus();
    offKey();
    offAuthor();
    for (const { handle } of all) handle.stop();
  };
}
