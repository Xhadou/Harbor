// The sign-in page's questions one after another: which follows, where back leads, and where a
// refusal is said. The cases are the Mac app's (GateStepsTests.swift).
import assert from "node:assert/strict";
import test from "node:test";
import { accountErrorMessage, messageIsAbout } from "../src/lib/account/error-messages.ts";
import {
  answers,
  back,
  canGoBack,
  dots,
  GATE_ASKS,
  next,
  openGate,
  placeOf,
  refused,
  rename,
  showCode,
  startOver,
  stands,
  trouble,
  turn,
  typed,
  type Gate,
  type GateForm,
} from "../src/lib/account/gate-desk.ts";
import {
  groupRecoveryKey,
  isWholeRecoveryKey,
  typedRecoveryKey,
} from "../src/lib/account/recovery-key.ts";

const CODE = "AAAAA-BBBBB-CCCCC-DDDDD";
const NEW = { known: false, ended: null, onboarded: false, failed: false, settling: false };
const KNOWN = { ...NEW, known: true };

const fill = (g: Gate, name = "sam", password = "long enough") =>
  typed(g, { username: name, password, again: password, key: CODE });
const times = (g: Gate, n: number, step: (g: Gate) => Gate = next) =>
  Array.from({ length: n }).reduce<Gate>(step, g);
const asks = (g: Gate) => g.trail.map((p) => p.ask);
const refuse = (g: Gate, code: string) => {
  const why = accountErrorMessage({ code });
  return refused(g, why, messageIsAbout(why));
};
const said = (g: Gate) => {
  const word = trouble(g);
  return word?.kind === "detail" ? word.detail : (word?.key ?? null);
};

test("a form is asked one thing at a time", () => {
  let g = openGate(KNOWN);
  assert.deepEqual(placeOf(g), { form: "signIn", ask: "name" });
  assert.equal(canGoBack(g), false);
  g = next(g);
  assert.equal(g.ask, "name", "nothing was typed");
  g = next(typed(g, { username: " sam " }));
  assert.equal(g.ask, "password");
  assert.deepEqual(asks(g), ["name"]);
  assert.equal(canGoBack(g), true);

  g = fill(turn(rename(g), "create"));
  const seen = [g.ask];
  for (let i = 0; i < 3; i++) {
    g = next(g);
    seen.push(g.ask);
  }
  assert.deepEqual(seen, ["name", "password", "again", "agree"]);
  assert.equal(g.busy, false, "the last one is sent by its own press");
  assert.equal(next(g).busy, true);
});

test("a wrong answer is said where it is, and goes as it is typed", () => {
  let g = openGate(NEW);
  assert.equal(g.form, "create");
  g = next(typed(g, { username: "a b" }));
  assert.equal(g.ask, "name");
  assert.equal(said(g), "3 to 24 letters, numbers, or underscores.");
  g = typed(g, { username: "sam" });
  assert.equal(said(g), null);
  g = next(typed(next(g), { password: "short" }));
  assert.equal(g.ask, "password");
  assert.equal(said(g), "At least 8 characters");
  g = next(typed(g, { password: "long enough" }));
  g = next(typed(g, { again: "long enougj" }));
  assert.equal(g.ask, "again");
  assert.equal(said(g), "Passwords don't match.");
  g = back(g);
  assert.equal(g.ask, "password");
  assert.equal(said(g), null);
  assert.equal(g.password, "long enough");
});

test("back leads the way one came", () => {
  let g = next(typed(openGate(KNOWN), { username: "sam" }));
  g = turn(typed(g, { password: "guess" }), "reset");
  assert.deepEqual(placeOf(g), { form: "reset", ask: "key" }, "the name is known already");
  assert.equal(g.password, "");
  g = back(g);
  assert.deepEqual(placeOf(g), { form: "reset", ask: "name" });
  g = back(g);
  assert.deepEqual(placeOf(g), { form: "signIn", ask: "password" });
  g = back(g);
  assert.deepEqual(placeOf(g), { form: "signIn", ask: "name" });
  assert.equal(canGoBack(g), false);
  assert.equal(back(g), g);

  // From one form to the other and back again is not a longer and longer way.
  g = times(g, 3, (at) => turn(turn(at, "create"), "signIn"));
  assert.deepEqual(g.trail, []);
});

test("a reset without a name asks for it first", () => {
  let g = fill(turn(openGate(KNOWN), "reset"));
  const seen = [g.ask];
  for (let i = 0; i < 3; i++) {
    g = next(g);
    seen.push(g.ask);
  }
  assert.deepEqual(seen, ["name", "key", "password", "again"]);
});

test("a taken name leads back to it, and the rest stands", () => {
  let g = times(fill(openGate(NEW)), 4);
  assert.equal(g.busy, true);
  assert.equal(back(g), g, "not while it is asked");
  assert.equal(turn(g, "signIn"), g);
  g = refuse(g, "username_taken");
  assert.equal(g.ask, "name");
  assert.equal(g.busy, false);
  assert.equal(said(g), "That username is already taken. Try a different one.");
  assert.deepEqual(g.trail, []);
  g = next(typed(g, { username: "sam2" }));
  assert.equal(g.ask, "agree");
  assert.deepEqual(asks(g), ["name", "password", "again"]);
  assert.equal(g.password, "long enough");

  // Back by hand, everything is asked again.
  assert.equal(next(rename(g)).ask, "password");
});

test("a wrong recovery key leads back to it and is sent again from there", () => {
  let g = times(fill(turn(openGate(KNOWN), "reset")), 4);
  g = refuse(g, "recovery_invalid");
  assert.equal(g.ask, "key");
  assert.equal(said(g), "That username and recovery key don't match.");
  g = next(typed(g, { key: "AAAAA-BBBBB-CCCCC-EEEEE" }));
  assert.equal(g.busy, true);
  assert.equal(g.ask, "key");
  g = refuse(g, "recovery_invalid");
  assert.equal(g.ask, "key");
  assert.notEqual(said(g), null);
});

test("a refusal about no one answer is said where it was sent", () => {
  const g = refuse(times(fill(openGate(KNOWN)), 2), "bad_credentials");
  assert.equal(g.ask, "password");
  assert.equal(said(g), "That username and password don't match. Check both and try again.");

  const made = refuse(times(fill(openGate(NEW)), 4), "rate_limited");
  assert.equal(made.ask, "agree");
  assert.equal(said(made), "Too many attempts in a row. Wait a minute, then try again.");
});

test("what a refusal is about", () => {
  const about = (e: object) => messageIsAbout(accountErrorMessage(e));
  assert.equal(about({ code: "username_taken" }), "name");
  assert.equal(about({ code: "blocked_text" }), "name");
  assert.equal(about({ code: "validation", reason: "reserved" }), "name");
  assert.equal(about({ message: "password_too_short" }), "password");
  assert.equal(about({ code: "recovery_invalid" }), "key");
  assert.equal(about({ code: "bad_credentials" }), null);
  assert.equal(about(new TypeError("Failed to fetch")), null);
  assert.equal(about({ detail: "taken" }), null);
});

test("an ended sign-in asks only for the password", () => {
  const g = openGate({ ...KNOWN, ended: "sam" });
  assert.equal(g.ended, true);
  assert.deepEqual(placeOf(g), g.start);
  assert.deepEqual(g.start, { form: "signIn", ask: "password" });
  assert.equal(g.username, "sam");
  assert.equal(back(g).ask, "name");
  // Whose it was may not be known.
  assert.equal(openGate({ ...KNOWN, ended: "" }).ask, "name");
});

test("a device from before accounts is told so where it starts", () => {
  const used = openGate({ ...NEW, onboarded: true });
  assert.equal(used.fromBefore, true);
  assert.deepEqual(placeOf(used), used.start);
  assert.deepEqual(used.start, { form: "create", ask: "name" });
  assert.equal(openGate(NEW).fromBefore, false);
  assert.equal(openGate({ ...KNOWN, onboarded: true }).fromBefore, false);
});

test("a new account shows its key and forgets what was typed", () => {
  const g = showCode(times(fill(openGate(NEW)), 4), CODE);
  assert.equal(g.step, "code");
  assert.equal(g.code, CODE);
  assert.equal(g.busy, false);
  assert.equal(canGoBack(g), false);
  assert.deepEqual([g.password, g.again, g.key], ["", "", ""]);
});

test("a sign-in that did not hold asks for the password again", () => {
  const g = startOver(times(fill(openGate(NEW)), 4));
  assert.deepEqual(placeOf(g), { form: "signIn", ask: "password" });
  assert.deepEqual(g.trail, [{ form: "signIn", ask: "name" }]);
  assert.equal(g.busy, false);
  assert.equal(g.password, "");
  assert.equal(said(g), "Something went wrong. Try again.");
});

test("a change of hands that failed is said until something is typed", () => {
  const g = openGate({ ...KNOWN, failed: true });
  assert.equal(said(g), "Something went wrong. Try again.");
  assert.equal(said(typed(g, { username: "s" })), null);
});

test("the dots count the key at the end, and go once the account is in", () => {
  const g = openGate(KNOWN);
  assert.deepEqual(dots(g), { count: 2, at: 0 });
  const made = times(fill(openGate(NEW)), 3);
  assert.deepEqual(dots(made), { count: 5, at: 3 });
  assert.deepEqual(dots(showCode(made, CODE)), { count: 5, at: 4 });
  assert.equal(dots(openGate({ ...KNOWN, settling: true })).at, null);
});

test("every form ends in a send once all of it is answered", () => {
  for (const form of Object.keys(GATE_ASKS) as GateForm[]) {
    let g = openGate(KNOWN);
    if (form !== "signIn") g = turn(g, form);
    g = fill(g);
    assert.ok(GATE_ASKS[form].every((ask) => answers(g, ask)));
    assert.equal(stands(g, { form, ask: "name" }), true);
    assert.equal(times(g, GATE_ASKS[form].length).busy, true, form);
  }
});

test("a recovery key goes into its blocks while it grows", () => {
  assert.equal(groupRecoveryKey(" aaaaa bbbbb-ccc"), "AAAAA-BBBBB-CCC");
  assert.equal(typedRecoveryKey("AAAAA", "AAAAAb"), "AAAAA-B");
  assert.equal(typedRecoveryKey("", "aaaaabbbbbcccccdddddzz"), CODE);
  // Taking a letter off leaves the rest alone, and so does putting one in between.
  assert.equal(typedRecoveryKey("AAAAA-B", "AAAAA-"), "AAAAA-");
  assert.equal(typedRecoveryKey("AAAA-BBBBB", "AAAxA-BBBBB"), "AAAxA-BBBBB");
  assert.equal(isWholeRecoveryKey(CODE), true);
  assert.equal(isWholeRecoveryKey("AAAAA-BBBBB"), false);
});
