import assert from "node:assert/strict";
import test from "node:test";
import { nameForUnnamed } from "../src/lib/guest-name";

test("a guest name stays the same from launch to launch until a real one is known", () => {
  assert.equal(nameForUnnamed("Guest 1234", "Guest 9999"), "Guest 1234");
  assert.equal(nameForUnnamed("Guest 1234", "Asha"), "Asha");
  assert.equal(nameForUnnamed("Me", "Guest 9999"), "Guest 9999");
  assert.equal(nameForUnnamed("", "Guest 9999"), "Guest 9999");
});
