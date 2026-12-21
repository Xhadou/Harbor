import assert from "node:assert/strict";
import { test } from "node:test";
import { kidPinHashes, kidPinOf, sameKidPin } from "../src/lib/kid-pin.ts";

const kid = (parentPinHash: string | null) => ({ age: 7, curfewMinutes: null, parentPinHash });

test("a profile from before the switch keeps opening without its parent PIN", () => {
  assert.deepEqual(kidPinOf({ passwordHash: null, kid: kid("p") }), { hash: "p", opens: false });
});

test("a PIN the profile had before it became a child's is the parent PIN", () => {
  assert.deepEqual(kidPinOf({ passwordHash: "own", kid: null }), { hash: "own", opens: true });
  assert.deepEqual(kidPinOf(null), { hash: null, opens: false });
});

test("the way in is locked with the same PIN, or not at all", () => {
  assert.deepEqual(kidPinHashes({ hash: "p", opens: true }), {
    passwordHash: "p",
    parentPinHash: "p",
  });
  assert.deepEqual(kidPinHashes({ hash: "p", opens: false }), {
    passwordHash: null,
    parentPinHash: "p",
  });
  assert.deepEqual(kidPinHashes({ hash: null, opens: true }), {
    passwordHash: null,
    parentPinHash: null,
  });
});

test("a form saved without touching the PIN changes neither lock", () => {
  const was = kidPinOf({ passwordHash: "own", kid: kid("p") });
  assert.equal(sameKidPin(was, { ...was }), true);
  assert.equal(sameKidPin(was, { ...was, opens: false }), false);
  assert.equal(sameKidPin({ hash: null, opens: true }, { hash: null, opens: false }), true);
});
