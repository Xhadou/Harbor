import assert from "node:assert/strict";
import test from "node:test";
import * as hold from "../src/lib/player/resume-hold.ts";
import { flushPromises, hookHarness } from "./helpers/hook-harness.ts";

const args = {
  metaId: "tt200",
  authKey: "fixture",
  season: undefined,
  episode: undefined,
  imdbId: null,
  imdbVerified: false,
  openingVid: "tt200",
};

function slowServer() {
  let answer!: (item: unknown) => void;
  let fail!: (error: Error) => void;
  const pending = new Promise((resolve, reject) => {
    answer = resolve;
    fail = reject;
  });
  const budgets: number[] = [];
  const h = hookHarness(
    "src/lib/player/resume-start.ts",
    "resolveStartMs",
    {
      "@/lib/resume": { readResumeEntry: () => null, saveResumeBatch: () => {} },
      "@/lib/cw-profile": { privateCwProfileId: () => null },
      "@/lib/player/resume-hold": hold,
      "@/lib/stremio": { libraryGetOneStrict: () => pending, episodeFromVideoId: () => null },
    },
    {
      // The budget runs out at once.
      setTimeout: (run: () => void, ms: number) => {
        budgets.push(ms);
        queueMicrotask(run);
        return 1;
      },
      clearTimeout: () => {},
    },
  );
  return { run: () => h.render(args), answer, fail, budgets };
}

const held = (ms: number) => hold.resumeHeld("tt200", undefined, undefined, ms);
const item = (timeOffset: number) => ({ _id: "tt200", state: { timeOffset, duration: 7200000 } });

test("a silent server holds the start for 4 s only, and its place is not saved over", async () => {
  const server = slowServer();
  assert.deepEqual(await server.run(), { ms: 0, fromRemote: false, finished: false });
  assert.deepEqual(server.budgets, [4000]);
  assert.equal(held(30000), true);
  server.answer(item(3000000));
  await flushPromises();
  assert.equal(held(120000), true);
  assert.equal(held(2950000), false);
  assert.equal(held(30000), false);
});

test("a late answer without a place lets progress be saved again", async () => {
  const server = slowServer();
  await server.run();
  server.answer(null);
  await flushPromises();
  assert.equal(held(30000), false);
});

test("a failed lookup keeps the hold until the film is clearly watched from the start", async () => {
  const server = slowServer();
  await server.run();
  server.fail(new Error("offline"));
  await flushPromises();
  assert.equal(held(30000), true);
  assert.equal(held(301000), false);
});
