import { readLocalRoster, setLocalPins } from "./roster-store";

/**
 * A profile's own PIN and a child's parent PIN, the same on every device of the account. They
 * travel in the profile's sealed vault: four digits hashed are as good as readable, so they
 * never go on the roster, which the server can read.
 *
 * Only a change made on this device stamps a new time, so a device without the PIN passes on
 * what it received instead of erasing it, and the newest change wins everywhere.
 */
export type SharedPin = { t: number; v: string | null };
export type PinKind = "own" | "parent";
/** `seen` is this device's hash when it was last looked at; `pin` is what travels. */
type PinState = { seen: string | null; pin?: SharedPin };

const PREFIX: Record<PinKind, string> = {
  own: "harbor.pin.v1.",
  parent: "harbor.parentpin.v1.",
};

const onRoster = (profileId: string) => readLocalRoster().find((x) => x.id === profileId);

/** The hash here, or undefined where this profile can hold none (a parent PIN on a grown-up's). */
function hashHere(kind: PinKind, profileId: string): string | null | undefined {
  const p = onRoster(profileId);
  if (!p) return undefined;
  if (kind === "own") return p.passwordHash ?? null;
  return p.kid ? (p.kid.parentPinHash ?? null) : undefined;
}

function readState(kind: PinKind, profileId: string): PinState | null {
  try {
    const raw = localStorage.getItem(PREFIX[kind] + profileId);
    return raw ? (JSON.parse(raw) as PinState) : null;
  } catch {
    return null;
  }
}

function writeState(kind: PinKind, profileId: string, state: PinState): void {
  try {
    localStorage.setItem(PREFIX[kind] + profileId, JSON.stringify(state));
  } catch {
    /* the next look stamps it again */
  }
}

/** Looks at the hash here, stamping a change made on this device. */
function look(kind: PinKind, profileId: string): PinState {
  const known = readState(kind, profileId);
  // Off this device (a Harbor sign-out) is not a PIN taken off.
  if (!onRoster(profileId)) return known ?? { seen: null };
  const hash = hashHere(kind, profileId) ?? null;
  if (known && hash === known.seen) return known;
  if (!known && hash === null) {
    const none: PinState = { seen: null };
    writeState(kind, profileId, none);
    return none;
  }
  // What arrived has been put in place: nobody changed it here.
  if (known?.pin && hash === known.pin.v) {
    const landed: PinState = { ...known, seen: hash };
    writeState(kind, profileId, landed);
    return landed;
  }
  // A PIN set here before PINs travelled gives way to the one the account already has.
  const t = !known && kind === "own" ? 1 : Math.max(Date.now(), (known?.pin?.t ?? 0) + 1);
  const next: PinState = { seen: hash, pin: { t, v: hash } };
  writeState(kind, profileId, next);
  return next;
}

/** What the profile's vault carries; undefined when it never had this PIN. */
export function pinToSend(kind: PinKind, profileId: string): SharedPin | undefined {
  return look(kind, profileId).pin;
}

/** Two devices with a PIN from before they travelled have the same time: one of them wins on both. */
function newer(a: SharedPin, b: SharedPin | undefined): boolean {
  if (!b || a.t !== b.t) return a.t > (b?.t ?? 0);
  return (a.v ?? "") > (b.v ?? "");
}

export function takePin(kind: PinKind, profileId: string, incoming: SharedPin): void {
  if (typeof incoming?.t !== "number") return;
  if (incoming.v !== null && typeof incoming.v !== "string") return;
  const state = look(kind, profileId);
  if (!newer(incoming, state.pin)) return;
  writeState(kind, profileId, { seen: state.seen, pin: { t: incoming.t, v: incoming.v } });
  enforcePins(profileId);
}

/**
 * Puts the PINs that arrived in force here. Again whenever the profiles change: one that
 * arrived before its profile became a child's waits for that.
 */
export function enforcePins(only?: string): void {
  for (const { id } of readLocalRoster()) {
    if (only !== undefined && id !== only) continue;
    for (const kind of ["own", "parent"] as const) {
      const hash = hashHere(kind, id);
      if (hash === undefined) continue;
      const { seen, pin } = look(kind, id);
      if (pin && pin.v !== hash && hash === seen) setLocalPins(id, { [kind]: pin.v });
    }
  }
}
