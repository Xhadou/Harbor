import type { AccountErrorMessage } from "./error-messages";
import { isWholeRecoveryKey } from "./recovery-key";

/**
 * What the sign-in page is at (the Mac app's GateDesk): it asks for one thing after another, and
 * knows where back leads and which question a refusal is about. Nothing here is drawn or sent;
 * the page does both (components/account-gate).
 */
export type GateForm = "signIn" | "create" | "reset";
export type GateAsk =
  | "name"
  | "key"
  | "password"
  | "again"
  /** Nothing to type: what making an account comes with, and the button for it. */
  | "agree";
export type GatePlace = { form: GateForm; ask: GateAsk };

/** What each form asks for, one thing after another. */
export const GATE_ASKS: Record<GateForm, readonly GateAsk[]> = {
  signIn: ["name", "password"],
  create: ["name", "password", "again", "agree"],
  reset: ["name", "key", "password", "again"],
};

export type Gate = {
  step:
    | "form"
    /** Signed in before a restart: its profiles have still to come. */
    | "checking"
    /** The account's recovery key, shown this once. */
    | "code";
  form: GateForm;
  ask: GateAsk;
  /** The places before this one, which is where back leads. */
  trail: readonly GatePlace[];
  /** Where the page began: what it has to say first stands there. */
  start: GatePlace;
  username: string;
  password: string;
  again: string;
  key: string;
  code: string;
  busy: boolean;
  /** What went wrong. */
  note: AccountErrorMessage | null;
  /** Went on without the right answer. */
  tried: boolean;
  /** Sent back to put one answer right: the ones after it stand. */
  mends: boolean;
  /** The last sign-in could not be let in. */
  failed: boolean;
  /** The sign-in was ended by something other than a sign-out here. */
  ended: boolean;
  /** This device was used before Harbor needed an account. */
  fromBefore: boolean;
};

/** A text to translate, or the service's own words. */
export type GateWord = { kind: "built-in"; key: string } | { kind: "detail"; detail: string };

const NAME = /^[a-zA-Z0-9_]{3,24}$/;
const samePlace = (a: GatePlace, b: GatePlace) => a.form === b.form && a.ask === b.ask;

export function openGate(about: {
  /** Somebody has been signed in here. */
  known: boolean;
  /** Whose sign-in was ended, "" when that is not known; null when none was. */
  ended: string | null;
  onboarded: boolean;
  failed: boolean;
  settling: boolean;
}): Gate {
  const start: GatePlace = about.known
    ? { form: "signIn", ask: about.ended ? "password" : "name" }
    : { form: "create", ask: "name" };
  return {
    step: about.settling ? "checking" : "form",
    ...start,
    start,
    trail: start.ask === "name" ? [] : [{ form: start.form, ask: "name" }],
    username: about.ended ?? "",
    password: "",
    again: "",
    key: "",
    code: "",
    busy: false,
    note: null,
    tried: false,
    mends: false,
    failed: about.failed,
    ended: about.ended !== null,
    fromBefore: !about.known && about.onboarded,
  };
}

export const placeOf = (g: Gate): GatePlace => ({ form: g.form, ask: g.ask });
export const stands = (g: Gate, place: GatePlace) => samePlace(g, place);
export const nameOf = (g: Gate) => g.username.trim();
export const canGoBack = (g: Gate) => g.step === "form" && !g.busy && g.trail.length > 0;

/** Whether what is typed for it will do. */
export function answers(g: Gate, ask: GateAsk): boolean {
  switch (ask) {
    case "name":
      return g.form === "signIn" ? nameOf(g) !== "" : NAME.test(nameOf(g));
    case "key":
      return isWholeRecoveryKey(g.key);
    case "password":
      return g.password.length >= (g.form === "signIn" ? 1 : 8);
    case "again":
      return g.again === g.password;
    case "agree":
      return true;
  }
}

const EMPTY = { password: "", again: "", key: "" };

function move(g: Gate, to: GatePlace): Gate {
  const seen = g.trail.findIndex((p) => samePlace(p, to));
  return {
    ...g,
    // A password typed for one is not the other's, but signing in and signing up share theirs.
    ...((to.form === "reset") !== (g.form === "reset") ? EMPTY : null),
    trail: seen >= 0 ? g.trail.slice(0, seen) : stands(g, to) ? g.trail : [...g.trail, placeOf(g)],
    form: to.form,
    ask: to.ask,
    note: null,
    tried: false,
  };
}

/** From one form to another. */
export function turn(g: Gate, form: GateForm): Gate {
  if (g.busy || form === g.form) return g;
  const named = g.ask !== "name" && NAME.test(nameOf(g));
  const at = move({ ...g, mends: false }, { form, ask: "name" });
  // The name was given on the way here.
  return form === "reset" && named ? move(at, { form, ask: "key" }) : at;
}

/** On to the next thing asked for; after the last it is `busy`, which means all of it is to be sent. */
export function next(g: Gate): Gate {
  if (g.busy || g.step !== "form") return g;
  if (!answers(g, g.ask)) return { ...g, note: null, tried: true };
  const asks = GATE_ASKS[g.form];
  const after = asks.slice(asks.indexOf(g.ask) + 1);
  const to = g.mends ? after.findIndex((ask) => ask === "agree" || !answers(g, ask)) : 0;
  if (to < 0 || to >= after.length) {
    if (!asks.every((ask) => answers(g, ask))) return g;
    return { ...g, busy: true, note: null, failed: false };
  }
  return after.slice(0, to + 1).reduce((at, ask) => move(at, { form: g.form, ask }), {
    ...g,
    mends: g.mends && after[to] !== "agree",
  });
}

export function back(g: Gate): Gate {
  const last = g.trail.at(-1);
  return canGoBack(g) && last ? move({ ...g, mends: false }, last) : g;
}

/** Back to the name, from anywhere after it. */
export function rename(g: Gate): Gate {
  if (!canGoBack(g) || g.ask === "name") return g;
  return move({ ...g, mends: false }, { form: g.form, ask: "name" });
}

/** Typing takes back what was said about it. */
export function typed(
  g: Gate,
  what: Partial<Pick<Gate, "username" | "password" | "again" | "key">>,
): Gate {
  return { ...g, ...what, note: null, tried: false, failed: false };
}

/** The service would not have it: said where the answer it is about was given. */
export function refused(g: Gate, note: AccountErrorMessage, about: GateAsk | null): Gate {
  const at = { ...g, busy: false, note };
  if (!about || about === g.ask) return at;
  const place: GatePlace = { form: g.form, ask: about };
  if (!g.trail.some((p) => samePlace(p, place))) return at;
  return { ...move({ ...at, mends: true }, place), note };
}

/** There is an account, and its recovery key to save. What was typed for it is gone. */
export const showCode = (g: Gate, code: string): Gate => ({
  ...g,
  ...EMPTY,
  busy: false,
  step: "code",
  code,
});

export const forgetTyped = (g: Gate): Gate => ({ ...g, ...EMPTY });

/** The sign-in did not hold. There is an account by now, and what was typed for it is gone. */
export const startOver = (g: Gate): Gate => ({
  ...g,
  ...EMPTY,
  step: "form",
  form: "signIn",
  ask: "password",
  trail: [{ form: "signIn", ask: "name" }],
  code: "",
  busy: false,
  note: null,
  tried: false,
  mends: false,
  failed: true,
});

/** The rule for an answer, under its field. */
export function ruleFor({ form, ask }: GatePlace): string | null {
  if (ask === "key") return "The 20-character key from when you created your account.";
  if (form === "signIn") return null;
  if (ask === "name") return "3 to 24 letters, numbers, or underscores.";
  return ask === "password" ? "At least 8 characters" : null;
}

/** What is wrong here. */
export function trouble(g: Gate): GateWord | null {
  if (g.note) return g.note;
  if (g.failed) return { kind: "built-in", key: "Something went wrong. Try again." };
  if (!g.tried || answers(g, g.ask)) return null;
  const key = g.ask === "again" && g.again ? "Passwords don't match." : ruleFor(g);
  return key ? { kind: "built-in", key } : null;
}

/** How far along this is; the recovery key at the end counts as a step too. `at` is null after it. */
export function dots(g: Gate): { count: number; at: number | null } {
  const asks = GATE_ASKS[g.form];
  const count = asks.length + (g.form === "signIn" ? 0 : 1);
  const at = { form: asks.indexOf(g.ask), code: count - 1, checking: null }[g.step];
  return { count, at };
}
