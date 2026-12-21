/**
 * How often a PIN may be guessed. A PIN is four digits, so what keeps it is the waiting: five
 * wrong tries are free, then each one more costs a wait that doubles. Kept in storage, so
 * neither closing the prompt nor relaunching Harbor gives the tries back.
 */
const KEY = "harbor.pintries.v1";
const FREE_TRIES = 5;
const FIRST_WAIT_MS = 30_000;
const MAX_WAIT_MS = 15 * 60_000;

/** Told to the prompts on screen, so each shows the wait. */
export const PIN_TRIED = "harbor:pin-tried";

/** A profile's own PIN, or the parent PIN that holds a child's profile. */
export type PinLock = `own:${string}` | `parent:${string}`;

export const ownPin = (profileId: string): PinLock => `own:${profileId}`;
export const parentPin = (profileId: string): PinLock => `parent:${profileId}`;

type Tries = { wrong: number; until: number };

function readAll(): Record<string, Tries> {
  try {
    const parsed = JSON.parse(localStorage.getItem(KEY) ?? "{}") as unknown;
    return parsed && typeof parsed === "object" ? (parsed as Record<string, Tries>) : {};
  } catch {
    return {};
  }
}

function write(lock: PinLock, tries: Tries | null): void {
  const all = readAll();
  if (tries) all[lock] = tries;
  else if (all[lock]) delete all[lock];
  else return;
  try {
    localStorage.setItem(KEY, JSON.stringify(all));
  } catch {
    /* the PIN is still checked, only not counted */
  }
}

/** How long until this PIN may be tried again; 0 when it may be now. */
export function pinWaitMs(lock: PinLock, now = Date.now()): number {
  const tries = readAll()[lock];
  if (!tries || !(tries.until > now)) return 0;
  if (tries.until - now <= MAX_WAIT_MS) return tries.until - now;
  // The clock was set back: the wait starts over rather than lasting for days.
  write(lock, { ...tries, until: now + MAX_WAIT_MS });
  return MAX_WAIT_MS;
}

/** Runs `verify` unless the PIN has to wait, and counts what it answers. */
export async function guardPin(lock: PinLock, verify: () => Promise<boolean>): Promise<boolean> {
  if (pinWaitMs(lock) > 0) return false;
  if (await verify()) {
    write(lock, null);
    return true;
  }
  const wrong = (readAll()[lock]?.wrong ?? 0) + 1;
  const over = wrong - FREE_TRIES;
  const wait = over < 0 ? 0 : Math.min(FIRST_WAIT_MS * 2 ** over, MAX_WAIT_MS);
  write(lock, { wrong, until: wait ? Date.now() + wait : 0 });
  window.dispatchEvent(new CustomEvent(PIN_TRIED));
  return false;
}

export function forgetTries(lock: PinLock): void {
  write(lock, null);
}

export function forgetPinTries(profileId: string): void {
  forgetTries(ownPin(profileId));
  forgetTries(parentPin(profileId));
}
