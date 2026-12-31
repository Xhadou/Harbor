import assert from "node:assert/strict";
import test, { mock } from "node:test";
import { HARBOR_API_BASE, HARBOR_TITLES_BASE } from "@/lib/config/endpoints";
import { directHostFor } from "@/lib/direct-host-policy";
import { resetNearDoor } from "@/lib/near-service";

/** Where it is asked first, and where when that door is shut. */
const SERVICE = `${HARBOR_TITLES_BASE}/titles`;
const BASE = `${HARBOR_API_BASE}/titles`;
const CINEMETA = "https://v3-cinemeta.strem.io";
const film = (id: string) => ({ id, type: "movie", name: id });
const json =
  (body: unknown, status = 200) =>
  () =>
    Promise.resolve(new Response(JSON.stringify(body), { status }));

Object.assign(globalThis, { window: { location: { hostname: "localhost" } } });

let asked: string[] = [];
type Answer = () => Promise<Response>;
/** `base`: what the service's own address says, when that isn't the same. */
let answers: { own: Answer; cinemeta: Answer; base?: Answer };
globalThis.fetch = ((url: string) => {
  asked.push(url);
  if (url.startsWith(BASE)) return (answers.base ?? answers.own)();
  return url.startsWith(SERVICE) ? answers.own() : answers.cinemeta();
}) as typeof fetch;

let run = 0;
/** The pause lasts for the module's life, so every test gets a module of its own. */
async function fresh(own: () => Promise<Response>, cinemeta = json({ metas: [film("tt2")] })) {
  asked = [];
  resetNearDoor();
  answers = { own, cinemeta };
  return (await import(
    `../src/lib/title-service.ts?run=${run++}`
  )) as typeof import("@/lib/title-service");
}

test("the service's answer is taken and Cinemeta isn't asked", async () => {
  const s = await fresh(json({ metas: [film("tt1")] }));
  const list = await s.titleList("movie", { genre: "Sci-Fi & Fantasy", skip: 100 });
  assert.deepEqual(
    list.map((m) => m.id),
    ["tt1"],
  );
  assert.deepEqual(asked, [
    `${SERVICE}/catalog/movie/top/genre=Sci-Fi%20%26%20Fantasy&skip=100.json`,
  ]);
});

test("the paths are the ones Cinemeta knows", async () => {
  const s = await fresh(json({}, 503));
  await s.titleList("series");
  await s.titleList("series", { search: "the wire" });
  await s.titleMeta("series", "tt0306414");
  assert.deepEqual(asked, [
    `${SERVICE}/catalog/series/top.json`,
    `${CINEMETA}/catalog/series/top.json`,
    `${CINEMETA}/catalog/series/top/search=the%20wire.json`,
    `${CINEMETA}/meta/series/tt0306414.json`,
  ]);
});

test("after a failure the service is left alone for ten minutes", async () => {
  mock.timers.enable({ apis: ["Date"], now: 1_000_000 });
  try {
    const s = await fresh(json({}, 404));
    assert.equal((await s.titleList("movie"))[0]?.id, "tt2");
    mock.timers.tick(10 * 60_000 - 1);
    await s.titleList("movie");
    assert.equal(asked.filter((u) => u.startsWith(SERVICE)).length, 1);
    mock.timers.tick(1);
    answers.own = json({ metas: [film("tt1")] });
    assert.equal((await s.titleList("movie"))[0]?.id, "tt1");
  } finally {
    mock.timers.reset();
  }
});

test("a device without a connection doesn't leave the service alone", async () => {
  const offline = () => Promise.reject(new TypeError("offline"));
  const s = await fresh(offline, offline);
  await assert.rejects(s.titleList("movie"));
  await assert.rejects(s.titleMeta("movie", "tt1"));
  // Nor does a service that fails while Cinemeta fails too.
  answers = { own: json({}, 503), cinemeta: json({}, 503) };
  assert.deepEqual(await s.titleList("movie"), []);
  await s.titleMeta("movie", "tt1");
  answers.own = json({ metas: [film("tt1")] });
  assert.equal((await s.titleList("movie"))[0]?.id, "tt1");
  assert.equal(asked.filter((u) => u.startsWith(SERVICE)).length, 5);
});

test("a card's question goes to Cinemeta, and to the service only when that fails", async () => {
  const s = await fresh(json({ meta: film("tt1") }), json({ meta: film("tt2") }));
  assert.equal((await s.titleMetaForCard("movie", "tt2")).meta?.id, "tt2");
  answers.cinemeta = json({ meta: null });
  assert.equal((await s.titleMetaForCard("movie", "tt2")).meta, null);
  assert.equal(asked.filter((u) => u.startsWith(SERVICE)).length, 0);
  for (const failed of [json({}, 500), () => Promise.reject(new TypeError("offline"))]) {
    answers.cinemeta = failed;
    assert.equal((await s.titleMetaForCard("movie", "tt1")).meta?.id, "tt1");
  }
  answers.own = json({}, 500);
  assert.equal((await s.titleMetaForCard("movie", "tt1")).settled, false);
});

test("a service that can't be reached or doesn't answer in JSON counts as failed", async () => {
  for (const own of [
    () => Promise.reject(new TypeError("offline")),
    () => Promise.resolve(new Response("<html>")),
  ]) {
    const s = await fresh(own);
    await s.titleList("movie");
    await s.titleList("movie");
    assert.equal(asked.filter((u) => u.startsWith(SERVICE)).length, 1);
    assert.equal(asked.filter((u) => u.startsWith(CINEMETA)).length, 2);
  }
});

test("a door that says nothing in time is a failure, also when only the body is missing", async () => {
  const stuck = () =>
    Promise.resolve({ status: 200, ok: true, json: () => new Promise(() => {}) } as Response);
  for (const own of [() => new Promise<Response>(() => {}), stuck]) {
    mock.timers.enable({ apis: ["setTimeout"] });
    try {
      const s = await fresh(own);
      const list = s.titleList("movie");
      await new Promise((r) => setImmediate(r));
      for (const [wait, doors] of [
        [3_000, 1],
        [5_000, 2],
      ] as const) {
        mock.timers.tick(wait - 1);
        await new Promise((r) => setImmediate(r));
        assert.equal(asked.length, doors);
        mock.timers.tick(1);
        await new Promise((r) => setImmediate(r));
      }
      assert.equal((await list)[0]?.id, "tt2");
    } finally {
      mock.timers.reset();
    }
  }
});

test("an empty first page asks Cinemeta, an empty later one is the end", async () => {
  const s = await fresh(json({ metas: [] }));
  assert.equal((await s.titleList("movie", { genre: "Drama" }))[0]?.id, "tt2");
  assert.deepEqual(await s.titleList("movie", { genre: "Drama", skip: 200 }), []);
  assert.equal((await s.titleList("movie", { search: "x" }))[0]?.id, "tt2");
  // None of it was a failure: the service was asked each time.
  assert.equal(asked.filter((u) => u.startsWith(SERVICE)).length, 3);
  assert.equal(asked.filter((u) => u.startsWith(CINEMETA)).length, 2);
});

test("a title the service doesn't know is asked of Cinemeta, and that isn't a failure", async () => {
  const s = await fresh(json({ meta: null }), json({ meta: film("tt9") }));
  assert.deepEqual((await s.titleMeta("movie", "tt9")).meta, film("tt9"));
  await s.titleMeta("movie", "tt9");
  assert.equal(asked.filter((u) => u.startsWith(SERVICE)).length, 2);
});

test("only a real answer about a title may be remembered", async () => {
  const s = await fresh(json({}, 500), json({}, 502));
  assert.equal((await s.titleMeta("movie", "tt9")).settled, false);
  answers.cinemeta = json({}, 404);
  assert.equal((await s.titleMeta("movie", "tt9")).settled, true);
});

const own = json({ metas: [film("own")] });
const doorsAsked = () => asked.map((u) => (u.startsWith(BASE) ? "own" : "near"));

test("a shut near door is passed by for ten minutes", async () => {
  mock.timers.enable({ apis: ["Date"], now: 1_000_000 });
  try {
    for (const shut of [
      () => Promise.reject(new TypeError("away")),
      () => Promise.resolve(new Response("The service can't be reached", { status: 503 })),
      () => Promise.resolve(new Response("<html>")),
    ]) {
      const s = await fresh(shut);
      assert.equal(s.titlesDoor(), SERVICE);
      answers.base = own;
      assert.equal((await s.titleList("movie"))[0]?.id, "own");
      assert.deepEqual(doorsAsked(), ["near", "own"]);
      assert.equal(s.titlesDoor(), BASE);
      await s.titleList("movie");
      assert.deepEqual(doorsAsked(), ["near", "own", "own"]);
      mock.timers.tick(10 * 60_000);
      await s.titleList("movie");
      assert.deepEqual(doorsAsked().slice(3), ["near", "own"]);
    }
  } finally {
    mock.timers.reset();
  }
});

test("the service's own word isn't asked for twice", async () => {
  for (const word of [json({ error: "titles_unavailable" }, 502), json({ metas: [] })]) {
    const s = await fresh(word);
    answers.base = own;
    assert.equal((await s.titleList("movie"))[0]?.id, "tt2");
    assert.equal(asked.filter((u) => u.startsWith(BASE)).length, 0);
  }
});

test("only the service's titles are fetched by the page itself", () => {
  assert.ok(directHostFor(`${BASE}/catalog/movie/top.json`));
  assert.equal(directHostFor(`${HARBOR_TITLES_BASE}/anything`), null);
  assert.ok(directHostFor(`${SERVICE}/catalog/movie/top.json`));
  assert.equal(directHostFor(`${HARBOR_API_BASE}/themes/api/me`), null);
});
