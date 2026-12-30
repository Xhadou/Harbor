import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import type * as MakingRoom from "../src/lib/download/making-room.ts";
import * as rules from "../src/lib/usage/storage-rules.ts";
import { ringArcs } from "../src/lib/usage/ring-arcs.ts";
import { formatDay, formatSize } from "../src/lib/usage/size.ts";
import { macSettingsBands, settingsBands } from "../src/views/settings/groups.ts";

type Item = {
  id: string;
  metaId: string;
  title: string;
  season: number | null;
  episode: number | null;
  path: string;
  status: string;
  receivedBytes: number;
  totalBytes: number | null;
  savedBy?: string;
  watchedAt?: number;
};

const DAY = 86_400_000;

function desk(items: Item[], watched: string[]) {
  const state = {
    items: new Map(items.map((item) => [item.id, item])),
    watched: new Set(watched),
    profile: "p1",
    rule: "never" as rules.DeleteWatched,
    limit: null as number | null,
    deleted: [] as string[],
  };
  const mocks: Record<string, unknown> = {
    "@/lib/active-profile-id": { activeScopedProfileId: () => state.profile },
    "@/lib/context-watched-state": {
      localWatched: (input: { meta: { id: string } }, key: string) =>
        state.watched.has(`${state.profile}|${input.meta.id}|${key}`) || undefined,
    },
    "@/lib/usage/storage-rules": rules,
    "./storage-prefs": {
      deleteWatchedRule: () => state.rule,
      downloadsLimitGb: () => state.limit,
    },
    "./downloads-store": {
      downloadsSnapshot: () => [...state.items.values()],
      markDownloadsWatched: (marks: Map<string, number | undefined>) => {
        for (const [id, watchedAt] of marks)
          state.items.set(id, { ...state.items.get(id)!, watchedAt });
      },
      runDownloadBatch: async (
        ids: string[],
        action: string,
        options: { protectedPaths: () => string[]; isValid: () => boolean },
      ) => {
        assert.equal(action, "delete");
        for (const id of ids) {
          if (!options.isValid()) continue;
          if (options.protectedPaths().includes(state.items.get(id)!.path)) continue;
          state.deleted.push(id);
          state.items.delete(id);
        }
        return { succeeded: ids, skipped: [], failed: [] };
      },
    },
  };
  const { outputText } = ts.transpileModule(
    readFileSync(new URL("../src/lib/download/making-room.ts", import.meta.url), "utf8"),
    { compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS } },
  );
  const module = { exports: {} };
  new Function("require", "module", "exports", outputText)(
    (name: string) => {
      assert.ok(name in mocks, name);
      return mocks[name];
    },
    module,
    module.exports,
  );
  return { state, room: module.exports as typeof MakingRoom };
}

const item = (id: string, over: Partial<Item> = {}): Item => ({
  id,
  metaId: id,
  title: id,
  season: null,
  episode: null,
  path: `D:\\Films\\${id}.mkv`,
  status: "done",
  receivedBytes: 1e9,
  totalBytes: 1e9,
  savedBy: "p1",
  ...over,
});

const mine = (...ids: string[]) => ids.map((id) => `p1|${id}|movie`);

test("what another profile saved is known as theirs, what nobody is known to have saved isn't", () => {
  const { state, room } = desk(
    [item("mine"), item("theirs", { savedBy: "p2" }), item("older", { savedBy: undefined })],
    [],
  );
  assert.equal(room.savedByOthers(["mine", "older"]), false);
  assert.equal(room.savedByOthers(["mine", "theirs"]), true);
  state.profile = "p2";
  assert.equal(room.savedByOthers(["theirs"]), false);
});

test("only watched downloads of the open profile go by themselves, never one that plays", async () => {
  const { state, room } = desk(
    [
      item("mine"),
      item("unseen"),
      item("theirs", { savedBy: "p2" }),
      item("older", { savedBy: undefined }),
      item("playing"),
      item("coming", { status: "downloading" }),
    ],
    mine("mine", "theirs", "older", "playing", "coming"),
  );
  state.rule = "now";
  await room.sweepWatched(() => "D:/Films/playing.mkv");
  assert.deepEqual(state.deleted, ["mine"]);
  // The player closed.
  await room.sweepWatched(() => null);
  assert.deepEqual(state.deleted, ["mine", "playing"]);
});

test("one the player opens while others are deleted stays", async () => {
  const { state, room } = desk([item("a"), item("b")], mine("a", "b"));
  state.rule = "now";
  let asked = 0;
  await room.sweepWatched(() => ((asked += 1) > 2 ? "D:\\Films\\b.mkv" : null));
  assert.deepEqual(state.deleted, ["a"]);
});

test("nothing goes without the rule, and the waiting starts when it was seen to be watched", async () => {
  const { state, room } = desk([item("a")], mine("a"));
  await room.sweepWatched(() => null);
  assert.deepEqual(state.deleted, []);
  const seen = state.items.get("a")!.watchedAt!;
  assert.ok(Date.now() - seen < 5000);

  state.rule = "day";
  await room.sweepWatched(() => null);
  assert.deepEqual(state.deleted, []);
  state.items.set("a", { ...state.items.get("a")!, watchedAt: seen - DAY });
  await room.sweepWatched(() => null);
  assert.deepEqual(state.deleted, ["a"]);
});

test("a mark that is taken back starts the waiting anew", () => {
  const { state, room } = desk([item("a")], mine("a"));
  room.noteWatched(1000);
  assert.equal(state.items.get("a")!.watchedAt, 1000);
  state.watched.clear();
  room.noteWatched(2000);
  assert.equal(state.items.get("a")!.watchedAt, undefined);
});

test("another profile's marks change nothing about what this one saved", () => {
  const { state, room } = desk([item("a")], [...mine("a"), "p2|a|movie"]);
  room.noteWatched(1000);
  state.profile = "p2";
  room.noteWatched(9000);
  assert.equal(state.items.get("a")!.watchedAt, 1000);
});

test("by hand goes what this profile watched, but nothing somebody else saved", () => {
  const episode = { metaId: "show", season: 1 };
  const { room } = desk(
    [
      item("e1", { ...episode, episode: 1 }),
      item("e2", { ...episode, episode: 2 }),
      item("older", { savedBy: undefined }),
      item("theirs", { savedBy: "p2" }),
      item("playing"),
    ],
    ["p1|show|1:1", ...mine("older", "theirs", "playing")],
  );
  const films = room.savedFilms();
  const playing = room.playingIds("D:\\Films\\playing.mkv");
  assert.deepEqual(
    room.watchedToDelete(films, playing).map((film) => film.id),
    ["e1", "older"],
  );
});

test("automatic downloads wait at the limit, with what is still on its way counted in full", () => {
  const { state, room } = desk(
    [item("a"), item("b", { status: "downloading", receivedBytes: 1e6, totalBytes: 3e9 })],
    [],
  );
  assert.equal(room.automaticDownloadFits(1e12), true);
  state.limit = 5;
  assert.equal(room.automaticDownloadFits(1e9), true);
  assert.equal(room.automaticDownloadFits(1.1e9), false);
  assert.equal(room.automaticDownloadFits(null), true);
  state.limit = 4;
  assert.equal(room.automaticDownloadFits(null), false);
});

test("a ring is full, shows the smallest part and leaves gaps", () => {
  const arcs = ringArcs([41e9, 5e9, 0, 1e3]);
  assert.equal(arcs[2].length, 0);
  assert.ok(arcs[3].length >= 0.8);
  const last = arcs[3];
  assert.ok(Math.abs(last.start + last.length + 1 - 100) < 1e-9);
  assert.ok(arcs[1].start >= arcs[0].length + 1 - 1e-9);
  assert.deepEqual(ringArcs([0, 7]), [
    { start: 0, length: 0 },
    { start: 0, length: 100 },
  ]);
  assert.deepEqual(ringArcs([0, 0]), [
    { start: 0, length: 0 },
    { start: 0, length: 0 },
  ]);
});

test("sizes are decimal and in the viewer's words", () => {
  assert.equal(formatSize(48_240_000_000), "48.2 GB");
  assert.equal(formatSize(112_400_000_000), "112 GB");
  assert.equal(formatSize(999_960_000), "1 GB");
  assert.equal(formatSize(12_300_000), "12 MB");
  assert.equal(formatSize(0), "0 MB");
  assert.match(formatSize(1_500_000_000, "fr"), /^1,5\s?Go$/);
  assert.equal(/[٠-٩]/.test(formatSize(1_500_000_000, "ar")), false);
  assert.equal(formatDay("2026-12-30"), "December 30, 2026");
});

test("a child's profile has neither page in its lists", () => {
  const all = (kid: boolean) => [
    ...settingsBands(kid).flatMap((band) => band.sections as string[]),
    ...macSettingsBands(true, kid).flatMap((band) => band.sections),
  ];
  assert.equal(all(false).filter((id) => id === "storage" || id === "usage").length, 4);
  assert.equal(all(true).filter((id) => id === "storage" || id === "usage").length, 0);
  assert.equal(all(false).length - all(true).length, 4);
});
