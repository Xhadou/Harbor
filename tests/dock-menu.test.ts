// @ts-expect-error Node test types are outside browser config.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside browser config.
import test from "node:test";
import {
  createQuitMenu,
  dockRecent,
  planDockLaunch,
  playFromDock,
  registerDockCard,
  setDockRecent,
} from "../src/lib/dock-menu";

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

const labels = { recentTitle: "Continue Watching", search: "Search", settings: "Settings" };
const list = [{ id: "a", title: "A" }];

test("the quit menu keeps the titles of a profile without a PIN", () => {
  const next = createQuitMenu();
  assert.deepEqual(next({ profileId: "p1", hasPin: false, recent: list, ...labels }), {
    profileId: "p1",
    recent: list,
    ...labels,
  });
});

test("the quit menu has no titles for a profile with a PIN", () => {
  const next = createQuitMenu();
  assert.deepEqual(next({ profileId: "p1", hasPin: true, recent: list, ...labels }).recent, []);
});

test("titles stay out after a PIN profile, since Home may still hold its list", () => {
  const next = createQuitMenu();
  next({ profileId: "locked", hasPin: true, recent: list, ...labels });
  assert.deepEqual(next({ profileId: "open", hasPin: false, recent: list, ...labels }).recent, []);
});

const open = { id: "open", passwordHash: null };
const locked = { id: "locked", passwordHash: "h" };

test("a title chosen while quit opens its profile when that profile has no PIN", () => {
  assert.deepEqual(planDockLaunch({ action: "resume", id: "a", profileId: "open" }, [open]), {
    selectProfileId: "open",
    action: { action: "resume", id: "a" },
  });
});

test("a title is dropped when its profile has gained a PIN or is gone", () => {
  const choice = { action: "resume", id: "a", profileId: "locked" };
  assert.equal(planDockLaunch(choice, [open, locked]), null);
  assert.equal(planDockLaunch(choice, [open]), null);
});

test("Search and Settings chosen while quit leave the profile picker to the user", () => {
  assert.deepEqual(planDockLaunch({ action: "search" }, [open]), {
    selectProfileId: null,
    action: { action: "search" },
  });
});
