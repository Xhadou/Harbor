// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import { armIds } from "../src/lib/providers/arm.ts";

const realFetch = globalThis.fetch;
test.after(() => {
  globalThis.fetch = realFetch;
});

const answering = (body: string, status = 200) => {
  globalThis.fetch = (async () => new Response(body, { status })) as typeof fetch;
};
const signal = new AbortController().signal;

test("an answer about another show is refused", async () => {
  answering('{"anidb":11365,"anilist":21264,"myanimelist":31223,"kitsu":11200}');
  await assert.rejects(armIds("kitsu", 7442, signal));
  assert.equal((await armIds("kitsu", 11200, signal))?.anilist, 21264);
});

test("an entry ARM does not know is no failure, a refusal is", async () => {
  answering("null");
  assert.equal(await armIds("kitsu", 7442, signal), null);
  answering("{}", 503);
  await assert.rejects(armIds("kitsu", 7442, signal));
});
