import "./_localstorage-stub.ts";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { forgetPinTries, guardPin, ownPin, parentPin, pinWaitMs } from "../src/lib/pin-guard.ts";

const wrong = async () => false;
const right = async () => true;

test("five wrong tries are free, then each one more waits twice as long", async (t: {
  mock: { timers: { enable: (o: object) => void; tick: (ms: number) => void } };
}) => {
  t.mock.timers.enable({ apis: ["Date"], now: 1_000_000 });
  const mum = ownPin("mum");
  for (let i = 0; i < 4; i += 1) await guardPin(mum, wrong);
  assert.equal(pinWaitMs(mum), 0);
  await guardPin(mum, wrong);
  assert.equal(pinWaitMs(mum), 30_000);

  // The right PIN is not even looked at while it waits.
  let asked = false;
  const watched = async () => (asked = true);
  assert.equal(await guardPin(mum, watched), false);
  assert.equal(asked, false);

  t.mock.timers.tick(30_000);
  await guardPin(mum, wrong);
  assert.equal(pinWaitMs(mum), 60_000);
  for (let i = 0; i < 10; i += 1) {
    t.mock.timers.tick(15 * 60_000);
    await guardPin(mum, wrong);
  }
  assert.equal(pinWaitMs(mum), 15 * 60_000, "never longer than a quarter of an hour");

  // Another profile's PIN, and the parent PIN, are counted apart.
  assert.equal(pinWaitMs(ownPin("dad")), 0);
  assert.equal(pinWaitMs(parentPin("mum")), 0);

  // The clock set back a day doesn't make it a day.
  assert.equal(pinWaitMs(mum, Date.now() - 86_400_000), 15 * 60_000);

  t.mock.timers.tick(15 * 60_000);
  assert.equal(await guardPin(mum, right), true);
  await guardPin(mum, wrong);
  assert.equal(pinWaitMs(mum), 0, "the right PIN gives the tries back");
  forgetPinTries("mum");
});
