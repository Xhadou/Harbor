import assert from "node:assert/strict";
import test from "node:test";

/**
 * Searches, reminders, hidden episodes and favourites used to be one list for everyone on the
 * device. Each profile now has its own; what the device had goes to the primary. A removed
 * profile leaves nothing behind.
 */
const store = new Map<string, string>();
const listeners = new Map<string, Set<() => void>>();
const g = globalThis as Record<string, unknown>;
g.localStorage = {
  getItem: (k: string) => store.get(k) ?? null,
  setItem: (k: string, v: string) => void store.set(k, String(v)),
  removeItem: (k: string) => void store.delete(k),
  clear: () => store.clear(),
  key: (i: number) => [...store.keys()][i] ?? null,
  get length() {
    return store.size;
  },
};
g.window = globalThis;
g.addEventListener = (name: string, fn: () => void) => {
  if (!listeners.has(name)) listeners.set(name, new Set());
  listeners.get(name)!.add(fn);
};
g.removeEventListener = (name: string, fn: () => void) => listeners.get(name)?.delete(fn);
g.dispatchEvent = () => true;

const KID = "p_kid_1";
const MAIN = "p_main_1";
const profiles = [{ id: KID }, { id: MAIN, isPrimary: true }];
function select(id: string) {
  store.set("harbor.profiles.v1", JSON.stringify({ profiles, activeId: id }));
  for (const fn of listeners.get("harbor:active-profile-changed") ?? []) fn();
}

const reminder = {
  id: "tt1",
  name: "One",
  type: "series",
  episodes: true,
  seasons: false,
  tone: "silent",
  lastNotifiedAt: 0,
  createdAt: 1,
};
store.set("harbor.profiles.v1", JSON.stringify({ profiles, activeId: KID }));
store.set("harbor.hiddenepisodes.v1", JSON.stringify(["tt1|1|2"]));
store.set("harbor.reminders.v1", JSON.stringify({ tt1: reminder }));
store.set("harbor.reminders.unseen.v1", JSON.stringify(["tt1"]));
store.set("harbor.iptv.pins.v1", JSON.stringify(["src::1"]));
store.set(
  "harbor.sports.favourites.v1",
  JSON.stringify({ leagues: ["eng.1"], teams: [], home: {} }),
);

const hidden = await import("@/lib/hidden-episodes");
const reminders = await import("@/lib/reminders");
const pins = await import("@/lib/iptv/pins");
const sports = await import("@/lib/sports/favourites");
const trakt = await import("@/lib/trakt/playback");
const { purgeProfileStorage } = await import("@/lib/profile-purge");
const { kidsSpecs } = await import("@/views/kids/kids-specs");

test("what the device had goes to the primary, and to nobody else", () => {
  assert.equal(hidden.isEpisodeHidden("tt1", 1, 2), false);
  assert.equal(reminders.listReminders().length, 0);
  assert.equal(pins.isPinned("src::1"), false);
  assert.deepEqual(sports.readFavourites().leagues, []);
  select(MAIN);
  assert.equal(hidden.isEpisodeHidden("tt1", 1, 2), true);
  assert.equal(reminders.getReminder("tt1")?.name, "One");
  assert.equal(pins.isPinned("src::1"), true);
  assert.deepEqual(sports.readFavourites().leagues, ["eng.1"]);
  for (const key of ["hiddenepisodes", "reminders", "reminders.unseen", "iptv.pins"]) {
    assert.equal(store.has(`harbor.${key}.v1`), false, `${key} is no longer shared`);
  }
});

test("what one profile sets stays with it", () => {
  select(KID);
  hidden.setEpisodeHidden("tt9", 1, 1, true);
  reminders.setReminder({ ...reminder, id: "tt9", type: "series", tone: "silent" });
  pins.togglePin("src::9");
  sports.toggleFavouriteLeague("esp.1");
  select(MAIN);
  assert.equal(hidden.isEpisodeHidden("tt9", 1, 1), false);
  assert.equal(reminders.getReminder("tt9"), undefined);
  assert.equal(pins.isPinned("src::9"), false);
  assert.deepEqual(sports.readFavourites().leagues, ["eng.1"]);
  select(KID);
  assert.equal(hidden.isEpisodeHidden("tt9", 1, 1), true);
  assert.equal(reminders.getReminder("tt9")?.id, "tt9");
});

test("a tracker's in-progress copy is only read by the profile it was made for", () => {
  const item = {
    _id: "tt5",
    external: "trakt",
    state: { timeOffset: 10, duration: 100 },
  } as never;
  select(MAIN);
  trakt.writeCachedTraktPlaybackItems([item]);
  assert.equal(trakt.readCachedTraktPlaybackItems().length, 1);
  select(KID);
  assert.equal(trakt.readCachedTraktPlaybackItems().length, 0);
  select(MAIN);
  assert.equal(trakt.readCachedTraktPlaybackItems().length, 1);
});

test("removing a profile takes everything with its id, and nothing of anyone else's", () => {
  const gone = [
    `harbor.auth.${KID}`,
    `harbor.settings-secrets.v1.${KID}`,
    `harbor.media-server.token.v1.${KID}.server1`,
    `harbor.discover.libImported.acc.${KID}`,
    `harbor.library.filters.movies.${KID}`,
    `harbor.trakt.watched.v1.${KID}`,
    `harbor.curfew.${KID}`,
    `harbor.sync.sealed.${KID}`,
  ];
  for (const key of gone) store.set(key, "x");
  store.set(`harbor.auth.${MAIN}`, "keep");
  store.set(`harbor.auth.${KID}2`, "keep");
  store.set(`other.${KID}`, "keep");
  store.set("harbor.pintries.v1", JSON.stringify({ [`own:${KID}`]: { wrong: 5, until: 1 } }));
  store.set(
    "harbor.media-server.connections.v1",
    JSON.stringify([
      { id: "server1", profileId: KID },
      { id: "server2", profileId: MAIN },
    ]),
  );
  purgeProfileStorage(KID);
  const left = [...store.keys()].filter((key) => key.split(".").includes(KID));
  assert.deepEqual(left, [`other.${KID}`]);
  assert.equal(store.get(`harbor.auth.${MAIN}`), "keep");
  assert.equal(store.get(`harbor.auth.${KID}2`), "keep");
  assert.doesNotMatch(store.get("harbor.pintries.v1") ?? "", new RegExp(KID));
  const servers = JSON.parse(store.get("harbor.media-server.connections.v1") ?? "[]");
  assert.deepEqual(
    servers.map((s: { id: string }) => s.id),
    ["server2"],
  );
});

test("the youngest get no unrated family series and no PG shelf", () => {
  const titles = (age: number) => kidsSpecs("key", age).map((row) => row.title);
  assert.ok(!titles(5).includes("Family TV Nights"));
  assert.ok(!titles(5).includes("G and PG Picks"));
  assert.ok(titles(5).includes("Family Movies"));
  assert.ok(titles(7).includes("Family TV Nights"));
  assert.ok(titles(7).includes("G and PG Picks"));
});
