import assert from "node:assert/strict";
import test from "node:test";
import { requestAppBack } from "../src/lib/app-back.ts";

test("visible and mouse Back use local handling before stack navigation without a Home fallback", () => {
  const events = new EventTarget();
  let pops = 0;
  let local = 0;
  const listener = (event: Event) => {
    event.preventDefault();
    local++;
  };
  events.addEventListener("harbor:local-back", listener);
  assert.equal(
    requestAppBack(
      true,
      () => {
        pops++;
      },
      events,
    ),
    true,
  );
  assert.equal(local, 1);
  assert.equal(pops, 0);
  events.removeEventListener("harbor:local-back", listener);
  assert.equal(
    requestAppBack(
      true,
      () => {
        pops++;
      },
      events,
    ),
    true,
  );
  assert.equal(pops, 1);
  assert.equal(
    requestAppBack(
      false,
      () => {
        pops++;
      },
      events,
    ),
    false,
  );
  assert.equal(pops, 1);
});
