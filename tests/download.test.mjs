import assert from "node:assert/strict";
import test from "node:test";
import { download } from "../scripts/download.mjs";

function answers(...statuses) {
  let asked = 0;
  globalThis.fetch = async () => new Response("file", { status: statuses[asked++] ?? 503 });
  return () => asked;
}

test("a server that is busy for a moment is asked again", async () => {
  const asked = answers(503, 503, 200);
  assert.equal((await download("https://example.com/a", {}, 0)).toString(), "file");
  assert.equal(asked(), 3);
});

test("one that stays busy ends the build, and says which file it was", async () => {
  const asked = answers();
  await assert.rejects(download("https://example.com/a", {}, 0), /example\.com\/a: 503/);
  assert.equal(asked(), 4);
});
