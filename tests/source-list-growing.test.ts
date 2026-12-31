import assert from "node:assert/strict";
import test from "node:test";
import { hookHarness } from "./helpers/hook-harness.ts";

function harness() {
  let reached: ((entry: { isIntersecting: boolean }) => void) | null = null;
  const h = hookHarness("src/views/play-picker/use-growing-limit.ts", "useGrowingLimit", {
    "@/lib/visibility": {
      observeWithin: (_el: unknown, _margin: string, cb: typeof reached) => {
        reached = cb;
        return () => {};
      },
    },
  });
  return { h, reach: () => reached?.({ isIntersecting: true }) };
}

const focusOn = (index: number) => {
  const rows = Array.from({ length: 100 }, (_, i) => ({
    contains: (target: unknown) => target === i,
  }));
  return { currentTarget: { children: rows }, target: index };
};

test("a long source list is drawn further as its end comes near", () => {
  const { h, reach } = harness();
  let list = h.render(100);
  assert.equal(list.limit, 30);
  list.endRef({});
  h.render(100);
  reach();
  assert.equal(h.render(100).limit, 60);
});

test("focus near the last drawn row draws the next ones, up to every row", () => {
  const { h } = harness();
  h.render(100).onFocus(focusOn(5));
  assert.equal(h.render(100).limit, 30);
  h.render(100).onFocus(focusOn(20));
  assert.equal(h.render(100).limit, 60);
  h.render(100).onFocus(focusOn(55));
  h.render(100).onFocus(focusOn(85));
  const list = h.render(100);
  assert.ok(list.limit >= 100);
  assert.equal(list.endRef, null);
});
