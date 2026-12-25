import assert from "node:assert/strict";
import test from "node:test";
import { row, summary } from "../scripts/windows-begin.mjs";

test("a film that shows late is told from one that never shows", () => {
  const steps = (frameMean) => ({ steps: [{ step: "play", frameMean }] });
  const rows = [
    row({ first: { asked: 80, picture: 2600 } }, steps(120)),
    row({ first: { asked: 90, picture: 6100 } }, steps(0)),
    row({ first: { asked: 90 } }, steps(0)),
    row({}, {}),
  ];
  assert.deepEqual(
    rows.map((one) => one.atPlay),
    ["picture", "black", "black", "missing"],
  );
  assert.deepEqual(summary(rows), {
    starts: 4,
    black: 2,
    never: 2,
    fastest: 2600,
    slowest: 6100,
  });
});
