import { currentAuthor } from "@/lib/theme-auth";
import {
  fetchSyncState,
  httpStatusOf,
  isAuthFailure,
  isRateLimited,
  isRejection,
  pushSyncWrites,
  rejectedKeyOf,
  resultKey,
  syncArm,
} from "./client";
import { ACCOUNT_KEY, SETTINGS_AGREED_PREFIX, removeKey, syncKeys } from "./keys";
import { sameValue } from "./same-value";
import { knownSyncIds, localIdFor, syncIdFor } from "./id-map";
import { clearAllParked, clearParked, park, readParked } from "./parked";
import { OWN_BACKEND_SECTIONS } from "./own-backend";
import { MAX_PUSH_BYTES, MAX_WRITES_PER_PUSH, byteLength, sectionLimit } from "./limits";
import {
  clearQueue,
  dropFromQueue,
  enqueueDirty,
  queueEntries,
  queueSize,
  queuedSince,
} from "./queue";
import {
  bindAccount,
  boundAccount,
  clearRevState,
  isHydrated,
  markHydrated,
  markPulledNow,
  forgetSent,
  markSent,
  matchesSent,
  revOf,
  setRev,
} from "./revs";
import { clearRosterSectionState, seedRosterFromLocal, setRosterFirstPull } from "./roster-section";
import { rosterWired } from "./roster-store";
import {
  applyRank,
  docKey,
  isAccountSection,
  isStructurallyEmpty,
  parseDocKey,
  registeredAccountSections,
  registeredProfileSections,
  sectionAdapter,
} from "./sections";
import { clearNotSyncing, patchSyncStatus, setNotSyncing } from "./status";
import {
  ACCOUNT_SCOPE,
  type PushWrite,
  type SectionKey,
  type SyncDoc,
  type SyncErrorKind,
} from "./types";

const RATE_LIMIT_BACKOFF_MS = 60000;
const REJECT_BACKOFF_MS = 60_000;

export type PullOutcome = { ok: true; firstPull: boolean } | { ok: false; reason: SyncErrorKind };
export type PushOutcome =
  | { ok: true; accepted: number; rejected: number }
  | { ok: false; reason: SyncErrorKind };

let rateLimitedUntil = 0;

export function rateLimitRemaining(now: number): number {
  return Math.max(0, rateLimitedUntil - now);
}

export function syncAccountId(): string {
  return currentAuthor()?.id ?? "";
}

export function resetSyncState(): void {
  clearRevState();
  clearQueue();
  clearAllParked();
  clearRosterSectionState();
  for (const key of syncKeys()) if (key.startsWith(SETTINGS_AGREED_PREFIX)) removeKey(key);
  removeKey(ACCOUNT_KEY);
  clearNotSyncing();
  patchSyncStatus({
    everPulled: false,
    queued: 0,
    queuedSince: null,
    lastPullAt: 0,
    lastPushAt: 0,
    lastError: null,
  });
}

function serialize(value: unknown): string {
  try {
    return JSON.stringify(value ?? null) ?? "null";
  } catch {
    return "";
  }
}

function resolveProfileId(scope: string, section: SectionKey): string | null {
  if (isAccountSection(section)) return scope === ACCOUNT_SCOPE ? "" : null;
  return localIdFor(scope);
}

// v1 ran in 1.0.25 builds without forgetSent, so its requeue was dropped as already sent.
const MOVED_KEY = "harbor.sync.own-backend.v2";

/**
 * Once per device: the sections that moved to the own service (own-backend.ts) were refused
 * by Harbor's server until now, and each refusal parked this device's copy, which nothing
 * sends again by itself. Send what this device holds now, and drop those parked copies:
 * they were never a conflict with another device, only a server that would not store them.
 */
function requeueMovedSections(): void {
  try {
    if (localStorage.getItem(MOVED_KEY)) return;
  } catch {
    return;
  }
  const keys = [
    ...registeredAccountSections()
      .filter((s) => OWN_BACKEND_SECTIONS.has(s))
      .map((s) => docKey(s, ACCOUNT_SCOPE)),
    ...registeredProfileSections()
      .filter((s) => OWN_BACKEND_SECTIONS.has(s))
      .flatMap((s) => knownSyncIds().map((id) => docKey(s, id))),
  ];
  for (const key of keys) {
    clearParked(key);
    // Earlier pushes to Harbor's server left sent hashes equal to what this device holds,
    // so without this prepareWrites drops the requeue as already sent.
    forgetSent(key);
    const parsed = parseDocKey(key);
    const adapter = parsed && sectionAdapter(parsed.section);
    const profileId = parsed && resolveProfileId(parsed.scope, parsed.section);
    if (!parsed || !adapter || profileId == null) continue;
    let value: unknown;
    try {
      value = adapter.read(profileId);
    } catch {
      continue;
    }
    if (!isStructurallyEmpty(value)) enqueueDirty(key);
  }
  try {
    localStorage.setItem(MOVED_KEY, "1");
  } catch {
    /* tried again after the next pull */
  }
}

function rankOf(key: string): number {
  const parsed = parseDocKey(key);
  return parsed ? applyRank(parsed.section) : Number.MAX_SAFE_INTEGER;
}

/**
 * Profiles that share their settings each have a document with them. Where they differ, because
 * 1.0.54 or the TV app wrote only one, the one written last is right, so it is taken in last.
 * `at` is the service's clock, never a device's. The key decides between equal ones, so that
 * every device ends with the same.
 */
function applyOrder(a: SyncDoc, b: SyncDoc): number {
  const by = a.at === b.at ? [a.key, b.key] : [a.at, b.at];
  return rankOf(a.key) - rankOf(b.key) || (by[0] < by[1] ? -1 : 1);
}

type Fields = Record<string, unknown>;
const isFields = (v: unknown): v is Fields => !!v && typeof v === "object" && !Array.isArray(v);

/** Whether two documents say the same wherever both say something: versions differ in their fields. */
function alike(a: unknown, b: unknown): boolean {
  if (!isFields(a) || !isFields(b)) return sameValue(a, b);
  return Object.keys(a).every((f) => !Object.hasOwn(b, f) || sameValue(a[f], b[f]));
}

/** The documents of the profiles whose section is the same as `profileId`'s, its own included. */
function sharedKeys(section: SectionKey, profileId: string): string[] {
  const ids = sectionAdapter(section)?.sharedWith?.(profileId) ?? [];
  return ids.flatMap((id) => syncIdFor(id) ?? []).map((syncId) => docKey(section, syncId));
}

/**
 * Sends what this device holds to every one of these documents, also to one that has it already.
 * Two devices doing this at once then meet at each, and the second takes in the first's. If each
 * sent only what the other did not, they would go on exchanging theirs.
 */
function sendAll(keys: string[]): void {
  for (const key of keys) {
    forgetSent(key);
    enqueueDirty(key);
  }
}

const SHARED_KEY = "harbor.sync.shared-settings.v1";

/**
 * Once per device. 1.0.54 sent a shared setting for the profile on screen alone, so the sharing
 * profiles' documents can differ, and a setting put back to what one of them still held was not
 * sent at all. Only a device that holds something else than the document written last has such a
 * change; one that merely took that document in must not send it over the other's. Nor one that is
 * `adopting`: what it holds came from the account just now.
 */
function sendUnsentShared(docs: SyncDoc[], adopting: boolean): void {
  try {
    if (localStorage.getItem(SHARED_KEY)) return;
    localStorage.setItem(SHARED_KEY, "1");
  } catch {
    return;
  }
  if (adopting) return;
  const byKey = new Map(docs.map((d) => [d.key, d]));
  for (const section of registeredProfileSections()) {
    const adapter = sectionAdapter(section);
    if (!adapter?.sharedWith) continue;
    const seen = new Set<string>();
    for (const syncId of knownSyncIds()) {
      const keys = sharedKeys(section, resolveProfileId(syncId, section) ?? "");
      if (keys.length === 0 || seen.has(keys[0])) continue;
      seen.add(keys[0]);
      const last = keys
        .flatMap((key) => byKey.get(key) ?? [])
        .sort(applyOrder)
        .at(-1);
      const profileId = last && localIdFor(parseDocKey(last.key)?.scope ?? "");
      if (!last || !profileId) continue;
      const mine = safeRead(adapter.read, profileId);
      if (isStructurallyEmpty(mine)) continue;
      if (!alike(mine, last.value) || adapter.cutShort?.(profileId, last.value)) sendAll(keys);
    }
  }
}

function refreshQueueStatus(): void {
  patchSyncStatus({ queued: queueSize(), queuedSince: queuedSince() });
}

function classify(e: unknown): SyncErrorKind {
  if (isRateLimited(e)) return "rate-limited";
  if (isAuthFailure(e)) return "auth";
  if (isRejection(e)) return "server";
  return "network";
}

function safeRead(read: (profileId: string) => unknown, profileId: string): unknown {
  try {
    return read(profileId);
  } catch {
    return undefined;
  }
}

/**
 * `adopting` is the first pull against an account. That pass replaces every local section
 * with the server's copy in one go, and it is the single highest volume overwrite in the
 * design: a user who has customised home, anime, catalogs and services over months loses
 * all of it the moment they sign in. parked.ts promises the loser is kept so it can be
 * re-pushed once, but that promise was only implemented for a rejected push, which is the
 * rarer case and the one with less at stake. Adoption parks too.
 */
function applyDocs(docs: SyncDoc[], adopting: boolean): Set<string> {
  const applied = new Set<string>();
  const changed: Array<[SyncDoc, string[]]> = [];
  for (const doc of [...docs].sort(applyOrder)) {
    const parsed = parseDocKey(doc.key);
    if (!parsed) continue;
    const adapter = sectionAdapter(parsed.section);
    if (!adapter) continue;
    const profileId = resolveProfileId(parsed.scope, parsed.section);
    if (profileId == null) continue;
    const queued = queueEntries().some((entry) => entry.key === doc.key);
    // Only within one account: what this device holds from another is not to be sent to this one.
    const repaired = adopting
      ? null
      : adapter.repair?.(profileId, doc.value, {
          seen: revOf(doc.key) === doc.rev,
          queued,
          agreed: (value) => matchesSent(doc.key, serialize(value)),
        });
    if (repaired != null) {
      try {
        if (adapter.write(profileId, repaired) === false) continue;
      } catch {
        continue;
      }
      setRev(doc.key, doc.rev);
      markSent(doc.key, serialize(doc.value));
      adapter.agreed?.(profileId, doc.value);
      enqueueDirty(doc.key);
      applied.add(doc.key);
      continue;
    }
    const mine = adapter.merge ? undefined : safeRead(adapter.read, profileId);
    if (
      mine !== undefined &&
      revOf(doc.key) > 0 &&
      revOf(doc.key) === doc.rev &&
      !isStructurallyEmpty(mine) &&
      !matchesSent(doc.key, serialize(mine))
    ) {
      // Without a change waiting this copy may be one the document never reached (1.0.54 with
      // another profile on screen), which must not pass for something chosen here.
      if (queued) adapter.agreed?.(profileId, doc.value);
      markHydrated(doc.key);
      continue;
    }
    const before = adopting && !adapter.merge ? safeRead(adapter.read, profileId) : undefined;
    const next = adapter.merge
      ? adapter.merge(adapter.read(profileId), doc.value)
      : adapter.keep && !adopting
        ? adapter.keep(profileId, doc.value)
        : doc.value;
    let outcome: void | boolean;
    try {
      outcome = adapter.write(profileId, next);
    } catch {
      continue;
    }
    if (outcome === false) continue;
    if (
      before !== undefined &&
      !isStructurallyEmpty(before) &&
      serialize(before) !== serialize(doc.value)
    ) {
      park(doc.key, before, doc.rev);
    }
    setRev(doc.key, doc.rev);
    // Stamped with the SERVER value, not the applied one. A replace section now matches
    // and will not be re-pushed; a merge section deliberately does not match, so the
    // merged result goes back up on the next flush.
    markSent(doc.key, serialize(doc.value));
    adapter.agreed?.(profileId, doc.value);
    if (adapter.keep && !sameValue(next, doc.value)) enqueueDirty(doc.key);
    if (adapter.sharedWith && !adopting && !sameValue(mine, safeRead(adapter.read, profileId)))
      changed.push([doc, sharedKeys(parsed.section, profileId)]);
    applied.add(doc.key);
  }
  // A change another app wrote for one profile goes to those sharing its settings.
  for (const [doc, keys] of changed) {
    const others = docs.filter((d) => keys.includes(d.key));
    if (others.some((d) => !alike(d.value, doc.value))) sendAll(keys);
  }
  return applied;
}

/**
 * A doc that arrived but could not be applied stays UNHYDRATED, so this device is never
 * allowed to push over a section it failed to adopt. Absence is different: a full state
 * GET is authoritative that the server holds nothing for that key, so it counts.
 */
function markHydrationAfterPull(docs: SyncDoc[], applied: Set<string>): void {
  const seen = new Set(docs.map((d) => d.key));
  for (const key of applied) markHydrated(key);
  for (const section of registeredAccountSections()) {
    const key = docKey(section, ACCOUNT_SCOPE);
    if (!seen.has(key)) markHydrated(key);
  }
  for (const section of registeredProfileSections()) {
    for (const syncId of knownSyncIds()) {
      const key = docKey(section, syncId);
      if (!seen.has(key)) markHydrated(key);
    }
  }
}

/**
 * A profile section the server has never held is queued from this device's copy, as the
 * roster is (settleRoster). Without this a section only went up after a local change, so a
 * Harbor sign-in carried nothing a profile had set before signing in: no device ever saw
 * this Mac's settings. Absent on a full state GET means nothing can be overwritten. A parked
 * key is left alone, so a section a server refuses is not resent on every pull. The own
 * backend's sections (the vault and the sealed stores) keep their own triggers and
 * requeueMovedSections.
 */
function seedAbsentSections(docs: SyncDoc[]): void {
  const seen = new Set(docs.map((d) => d.key));
  for (const section of registeredProfileSections()) {
    if (OWN_BACKEND_SECTIONS.has(section)) continue;
    const adapter = sectionAdapter(section);
    if (!adapter) continue;
    for (const syncId of knownSyncIds()) {
      const key = docKey(section, syncId);
      if (seen.has(key) || readParked(key)) continue;
      const profileId = resolveProfileId(syncId, section);
      if (profileId == null) continue;
      const value = safeRead(adapter.read, profileId);
      if (value !== undefined && !isStructurallyEmpty(value)) enqueueDirty(key);
    }
  }
}

/**
 * The roster is queued after every pull rather than only when it changed. prepareWrites
 * drops it again when it already matches the server, so the cost of being wrong is one
 * map lookup, and the cost of being right is that a newly seeded or newly adopted
 * household reaches the account without waiting for the user to touch something.
 */
function settleRoster(docs: SyncDoc[]): void {
  if (!sectionAdapter("profiles")) return;
  const key = docKey("profiles", ACCOUNT_SCOPE);
  if (!docs.some((d) => d.key === key)) {
    seedRosterFromLocal();
    enqueueDirty(key);
    return;
  }
  // The account already holds a roster. Pushing ours before the apply path can adopt
  // theirs is the "second device overwrites the account" move, so stay read only.
  if (rosterWired()) enqueueDirty(key);
}

/** Only after a full state GET: a section it does not list is one the server does not hold. */
async function settleAccountSections(docs: SyncDoc[]): Promise<void> {
  const held = new Set(docs.map((d) => d.key));
  for (const entry of queueEntries()) held.add(entry.key);
  for (const section of registeredAccountSections()) {
    await sectionAdapter(section)?.afterPull?.(held.has(docKey(section, ACCOUNT_SCOPE)));
  }
}

export async function runPull(signal?: AbortSignal): Promise<PullOutcome> {
  const arm = syncArm();
  if (arm !== "ok") {
    patchSyncStatus({ armed: false, phase: arm === "signed-out" ? "signed-out" : "no-refresh" });
    return { ok: false, reason: "auth" };
  }
  const account = syncAccountId();
  if (!account) {
    patchSyncStatus({ armed: false, phase: "signed-out" });
    return { ok: false, reason: "auth" };
  }
  const bound = boundAccount();
  const firstPull = bound !== account;
  patchSyncStatus({
    armed: true,
    rosterWired: rosterWired(),
    phase: firstPull ? "first-pull" : "pulling",
  });

  let state;
  try {
    state = await fetchSyncState(signal);
  } catch (e) {
    const reason = classify(e);
    if (reason === "rate-limited") rateLimitedUntil = Date.now() + RATE_LIMIT_BACKOFF_MS;
    patchSyncStatus({ phase: firstPull ? "first-pull-failed" : "idle", lastError: reason });
    return { ok: false, reason };
  }

  // AFTER the request, never before it. This used to run at the top of runPull on every
  // attempt while the account was unbound, and resetSyncState clears the queue, the
  // parked copies and the tombstones. A TV that could not reach the server therefore
  // deleted the user's offline edits every eight seconds, on a pull that never happened,
  // and a profile deleted offline lost its tombstone so the delete never propagated.
  //
  // Only an account SWITCH discards pending work, because that work belongs to somebody
  // else's data. Binding an account for the first time keeps it: those are this user's
  // own unsent edits, and clearing rev bookkeeping is enough.
  if (firstPull) {
    if (bound) resetSyncState();
    else clearRevState();
    setRosterFirstPull(true);
  }

  const applied = applyDocs(state.docs, firstPull);
  // settleRoster before markHydrationAfterPull: the syncIds are minted inside settleRoster
  // and hydration is computed from knownSyncIds(), so the old order left every
  // profile-scoped key unhydrated on a brand new account and withheld the user's very
  // first customisation until the next scheduled pull.
  settleRoster(state.docs);
  markHydrationAfterPull(state.docs, applied);
  seedAbsentSections(state.docs);
  requeueMovedSections();
  sendUnsentShared(state.docs, firstPull);
  bindAccount(account);
  await settleAccountSections(state.docs);
  markPulledNow();
  if (firstPull) setRosterFirstPull(false);
  patchSyncStatus({
    phase: "idle",
    everPulled: true,
    rosterWired: rosterWired(),
    lastPullAt: Date.now(),
    lastError: null,
  });
  return { ok: true, firstPull };
}

type Prepared = {
  write: PushWrite;
  serialized: string;
  section: SectionKey;
  profileId: string;
  bytes?: number;
};

function prepareWrites(): Prepared[] {
  const out: Prepared[] = [];
  for (const entry of queueEntries()) {
    const key = entry.key;
    const parsed = parseDocKey(key);
    if (!parsed) {
      dropFromQueue(key);
      continue;
    }
    // THE HYDRATION GATE. No push for a section this process has not pulled.
    if (!isHydrated(key)) continue;
    const adapter = sectionAdapter(parsed.section);
    if (!adapter) continue;
    const profileId = resolveProfileId(parsed.scope, parsed.section);
    if (profileId == null) continue;
    const baseRev = revOf(key);
    if (entry.clear) {
      out.push({
        write: { key, baseRev, clear: true },
        serialized: "",
        section: parsed.section,
        profileId,
      });
      continue;
    }
    let value: unknown;
    try {
      value = adapter.read(profileId);
    } catch {
      dropFromQueue(key);
      continue;
    }
    // Held, NOT dropped. An adapter reading empty is almost always a store that has not
    // loaded yet, so sending it would wipe the account. But deleting the queue entry
    // threw the user's edit away and let the next pull re-apply the server's older doc
    // over it, so the edit was not merely skipped, it was reverted on a timer. Holding
    // costs a pending entry that clears itself as soon as the store has real content.
    // A deliberate reset to default is a CLEAR and must come through markSectionCleared;
    // an adapter cannot express it by writing an empty value.
    if (isStructurallyEmpty(value)) continue;
    const serialized = serialize(value);
    if (matchesSent(key, serialized)) {
      dropFromQueue(key);
      continue;
    }
    const bytes = byteLength(serialized);
    if (bytes > sectionLimit(parsed.section)) {
      park(key, value, revOf(key));
      dropFromQueue(key);
      setNotSyncing(key, true);
      continue;
    }
    out.push({
      write: { key, baseRev, value },
      serialized,
      section: parsed.section,
      profileId,
      bytes,
    });
  }
  return capPush(out);
}

/**
 * The server refuses a push carrying more than MAX_WRITES_PER_PUSH writes or
 * MAX_PUSH_BYTES of value, and it refuses the WHOLE batch rather than the offending
 * write. An uncapped client therefore sends an over-limit batch, takes a 413, retries
 * the identical batch on the next tick and never drains: every section behind it is
 * stalled for as long as the account stays dirty. Sending a prefix that fits leaves the
 * rest queued for the next pass instead.
 */
function capPush(all: Prepared[]): Prepared[] {
  const out: Prepared[] = [];
  let bytes = 0;
  for (const entry of all) {
    if (out.length >= MAX_WRITES_PER_PUSH) break;
    const next = bytes + (entry.bytes ?? 0);
    if (out.length > 0 && next > MAX_PUSH_BYTES) break;
    out.push(entry);
    bytes = next;
  }
  return out;
}

function onRejected(prepared: Prepared, current: SyncDoc): void {
  const adapter = sectionAdapter(prepared.section);
  if (!adapter) return;
  const key = prepared.write.key;
  const mine = "value" in prepared.write ? prepared.write.value : undefined;
  // The server holds no document here (it was cleared): nothing to take in, and writing
  // the null would blank this section. A rejected clear is done already; a value goes
  // again at revision 0, the only base that recreates a document.
  if (current.value == null) {
    setRev(key, current.rev);
    dropFromQueue(key);
    if (mine === undefined) return;
    forgetSent(key);
    enqueueDirty(key);
    return;
  }
  const next = adapter.merge
    ? adapter.merge(adapter.read(prepared.profileId), current.value)
    : adapter.keep
      ? adapter.keep(prepared.profileId, current.value)
      : current.value;
  let outcome: void | boolean;
  try {
    outcome = adapter.write(prepared.profileId, next);
  } catch {
    dropFromQueue(key);
    return;
  }
  if (outcome === false) {
    // Withhold the rev so the next pull retries the apply, but drop the key so this
    // does not become a losing push every five seconds forever.
    dropFromQueue(key);
    return;
  }
  setRev(key, current.rev);
  markSent(key, serialize(current.value));
  adapter.agreed?.(prepared.profileId, current.value);
  dropFromQueue(key);
  if (prepared.section === "profiles" || adapter.merge || adapter.keep) {
    enqueueDirty(key);
    return;
  }
  // A rejected CLEAR has no value of its own. Parking the undefined would write null back
  // into the adapter if the user ever chose "restore my version", wiping the section.
  if (mine === undefined) return;
  park(key, mine, current.rev);
}

/** Whether the section was changed after `sent` was read from it. */
function changedSince(sent: Prepared): boolean {
  const key = sent.write.key;
  if ("clear" in sent.write) return queueEntries().some((e) => e.key === key && !e.clear);
  const adapter = sectionAdapter(sent.section);
  const now = adapter && safeRead(adapter.read, sent.profileId);
  return now != null && !isStructurallyEmpty(now) && serialize(now) !== sent.serialized;
}

export async function runPush(): Promise<PushOutcome> {
  const arm = syncArm();
  if (arm !== "ok") {
    patchSyncStatus({ armed: false, phase: arm === "signed-out" ? "signed-out" : "no-refresh" });
    return { ok: false, reason: "auth" };
  }
  if (Date.now() < rateLimitedUntil) return { ok: false, reason: "rate-limited" };

  const prepared = prepareWrites();
  refreshQueueStatus();
  if (prepared.length === 0) return { ok: true, accepted: 0, rejected: 0 };

  patchSyncStatus({ phase: "pushing" });
  let response;
  try {
    response = await pushSyncWrites(prepared.map((p) => p.write));
  } catch (e) {
    const reason = classify(e);
    if (reason === "rate-limited") rateLimitedUntil = Date.now() + RATE_LIMIT_BACKOFF_MS;
    if (reason === "server") {
      // The batch was refused whole. Park and drop the write the server named so the rest
      // can drain; when it named none, drop the largest so the batch shrinks every pass
      // instead of resending the same refused bytes forever.
      const named = rejectedKeyOf(e);
      const victim =
        prepared.find((entry) => entry.write.key === named) ??
        prepared.reduce((worst, entry) =>
          (entry.bytes ?? 0) > (worst.bytes ?? 0) ? entry : worst,
        );
      if (victim) {
        const mine = "value" in victim.write ? victim.write.value : undefined;
        if (mine !== undefined) park(victim.write.key, mine, revOf(victim.write.key));
        dropFromQueue(victim.write.key);
        // 413 is the size refusal; a 422 is a malformed write, not one too large.
        if (httpStatusOf(e) === 413) setNotSyncing(victim.write.key, true);
        refreshQueueStatus();
      }
      rateLimitedUntil = Date.now() + REJECT_BACKOFF_MS;
    }
    patchSyncStatus({ phase: "idle", lastError: reason });
    return { ok: false, reason };
  }

  const byKey = new Map(prepared.map((p) => [p.write.key, p]));
  let accepted = 0;
  let rejected = 0;
  const refused: Prepared[] = [];
  // The server is not built yet. If it echoes results positionally without a key, fall
  // back to the request order rather than silently re-pushing every accepted write.
  for (const [index, result] of response.results.entries()) {
    const entry = byKey.get(resultKey(result)) ?? prepared[index];
    if (!entry) continue;
    const key = entry.write.key;
    if (result.ok) {
      setRev(key, result.rev);
      if (entry.serialized) markSent(key, entry.serialized);
      if ("value" in entry.write) {
        const adapter = sectionAdapter(entry.section);
        adapter?.accepted?.(entry.profileId, entry.write.value);
        adapter?.agreed?.(entry.profileId, entry.write.value);
      }
      clearParked(key);
      if (!changedSince(entry)) dropFromQueue(key);
      setNotSyncing(key, false);
      accepted += 1;
      continue;
    }
    rejected += 1;
    onRejected(entry, result.current);
    refused.push(entry);
  }
  // What was taken in is every sharing profile's, and another of their documents may just have
  // been given this device's instead.
  for (const { section, profileId } of refused) {
    const stale = sharedKeys(section, profileId).filter((key) => {
      const id = localIdFor(parseDocKey(key)?.scope ?? "");
      const mine = id && safeRead(sectionAdapter(section)!.read, id);
      return mine && !matchesSent(key, serialize(mine));
    });
    if (stale.length > 0) sendAll(sharedKeys(section, profileId));
  }
  patchSyncStatus({ phase: "idle", lastPushAt: Date.now(), lastError: null });
  refreshQueueStatus();
  return { ok: true, accepted, rejected };
}
