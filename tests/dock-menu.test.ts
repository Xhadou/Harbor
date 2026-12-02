// @ts-expect-error Node test types are outside browser config.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside browser config.
import test from "node:test";
import { dockRecent, playFromDock, registerDockCard, setDockRecent } from "../src/lib/dock-menu";

test("the Dock lists Home's order with the cards' own labels, kept after they unmount", () => {
  setDockRecent([
    { id: "a", title: "A raw" },
    { id: "b", title: "B", subtitle: "S1 E2" },
  ]);
  const off = registerDockCard("a", "A shown", "S3 E4", async () => {});
  assert.deepEqual(dockRecent(), [
    { id: "a", title: "A shown", subtitle: "S3 E4" },
    { id: "b", title: "B", subtitle: "S1 E2" },
  ]);
  off();
  assert.deepEqual(dockRecent()[0], { id: "a", title: "A shown", subtitle: "S3 E4" });
});

test("a Dock choice plays through a mounted card without leaving the page", async () => {
  let plays = 0;
  let homes = 0;
  registerDockCard("m", "M", "", async () => void plays++);
  assert.equal(await playFromDock("m", () => void homes++), true);
  assert.equal(plays, 1);
  assert.equal(homes, 0);
});

test("a Dock choice brings Home up and waits for the card when none is mounted", async () => {
  let plays = 0;
  let homes = 0;
  const showHome = () => {
    homes++;
    setTimeout(() => registerDockCard("late", "Late", undefined, async () => void plays++), 150);
  };
  assert.equal(await playFromDock("late", showHome), true);
  assert.equal(homes, 1);
  assert.equal(plays, 1);
});

test("a Dock choice gives up when the card never appears", async () => {
  assert.equal(await playFromDock("gone", () => {}, 250), false);
});

test("a Dock choice never plays a card that has unmounted", async () => {
  let plays = 0;
  registerDockCard("u", "U", undefined, async () => void plays++)();
  assert.equal(await playFromDock("u", () => {}, 200), false);
  assert.equal(plays, 0);
});
