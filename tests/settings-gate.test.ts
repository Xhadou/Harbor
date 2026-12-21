import assert from "node:assert/strict";
import test from "node:test";
import { enterSettings, holdSettings } from "@/lib/settings-gate";

test("Settings opens only once what holds it lets it", () => {
  let opened = 0;
  const open = () => void (opened += 1);
  enterSettings(open);
  assert.equal(opened, 1);

  let asked: (() => void) | null = null;
  const stop = holdSettings((next) => void (asked = next));
  enterSettings(open);
  assert.equal(opened, 1);
  asked!();
  assert.equal(opened, 2);

  // A hold that has been replaced must not lift the one after it.
  const stopLater = holdSettings(() => {});
  stop();
  enterSettings(open);
  assert.equal(opened, 2);
  stopLater();
  enterSettings(open);
  assert.equal(opened, 3);
});
