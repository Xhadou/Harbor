import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import { pickEpisodeFile } from "../src/lib/streams/episode-file.ts";
import { hashFromMagnet, magnetFromHash } from "../src/lib/debrid/types.ts";
import { createLibraryCache } from "../src/lib/debrid/library-cache.ts";

const links = [
  { link: "https://fixture.invalid/episode1", filename: "Show.S01E01.mkv", size: 200 },
  { link: "https://fixture.invalid/episode2", filename: "Show.S01E02.mkv", size: 100 },
];
const files = links.map((l) => ({ n: l.filename, s: l.size, l: l.link }));
const ready = { id: 42, statusCode: 4, files };

function fixture(magnets: unknown, held: unknown = null) {
  const requests: URL[] = [];
  const bodies: string[] = [];
  const mocks: Record<string, unknown> = {
    "@/lib/debug": { dlog() {}, dwarn() {} },
    "@/lib/streams/episode-file": { pickEpisodeFile },
    "./types": { hashFromMagnet, magnetFromHash },
    "./library-cache": { createLibraryCache },
    "@/lib/safe-fetch": {
      safeFetch: async (url: string, init?: { body?: string }) => {
        const parsed = new URL(url);
        requests.push(parsed);
        bodies.push(decodeURIComponent(init?.body ?? ""));
        let data: unknown;
        if (parsed.pathname === "/v4/magnet/upload") data = { magnets: [{ id: 42 }] };
        else if (parsed.pathname === "/v4.1/magnet/status") data = { magnets };
        else if (parsed.pathname === "/v4/magnet/files" && held) data = { magnets: held };
        else if (parsed.pathname.endsWith("/link/unlock")) {
          data = { link: parsed.searchParams.get("link"), filename: "Show.mkv", filesize: 200 };
        } else throw new Error(`Unexpected fixture path: ${parsed.pathname}`);
        return { ok: true, status: 200, json: async () => ({ status: "success", data }) };
      },
    },
  };
  const compiled = ts.transpileModule(readFileSync("src/lib/debrid/alldebrid.ts", "utf8"), {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  }).outputText;
  const exports: Record<string, any> = {};
  new Function("require", "exports", "setTimeout", "clearTimeout", compiled)(
    (id: string) => {
      assert.ok(Object.hasOwn(mocks, id), `Unexpected dependency: ${id}`);
      return mocks[id];
    },
    exports,
    (fn: () => void) => {
      queueMicrotask(fn);
      return 1;
    },
    () => {},
  );
  return { client: exports.createAllDebrid("fixture-key"), requests, bodies };
}

for (const shape of ["array", "singleton"] as const) {
  test(`ready ${shape} response resolves the selected magnet immediately`, async () => {
    const f = fixture(shape === "array" ? [ready] : ready);
    const result = await f.client.playableUrl(
      "fixture-hash",
      undefined,
      new AbortController().signal,
    );
    assert.equal(result.ok, true);
    assert.equal(result.data.url, links[0].link);
    assert.equal(f.requests.length, 3, "upload, one status, unlock; no needless polling");
    assert.equal(f.bodies[1], "id=42");
  });
}

test("selects the requested ID from an array instead of the first magnet", async () => {
  const f = fixture([
    { ...ready, id: 99, files: [{ ...files[0], l: "https://fixture.invalid/wrong" }] },
    ready,
  ]);
  const result = await f.client.playableUrl(
    "fixture-hash",
    undefined,
    new AbortController().signal,
  );
  assert.equal(result.ok, true);
  assert.equal(result.data.url, links[0].link);
});

test("accepts a string-encoded response ID without mixing up magnets", async () => {
  const f = fixture([{ ...ready, id: "42" }]);
  const result = await f.client.playableUrl(
    "fixture-hash",
    undefined,
    new AbortController().signal,
  );
  assert.equal(result.ok, true);
});

test("terminal status for the requested magnet is returned without polling", async () => {
  const f = fixture([{ ...ready, statusCode: 5 }]);
  const result = await f.client.playableUrl(
    "fixture-hash",
    undefined,
    new AbortController().signal,
  );
  assert.equal(result.ok, false);
  assert.equal(result.code, "status-5");
  assert.equal(f.requests.length, 2);
});

test("a missing requested ID never unlocks a different ready magnet", async () => {
  const f = fixture([{ ...ready, id: 99 }]);
  const result = await f.client.playableUrl(
    "fixture-hash",
    undefined,
    new AbortController().signal,
  );
  assert.equal(result.ok, false);
  assert.equal(result.code, "no-link");
  assert.equal(f.requests.filter((url) => url.pathname.endsWith("/magnet/status")).length, 12);
  assert.equal(
    f.requests.some((url) => url.pathname.endsWith("/link/unlock")),
    false,
  );
});

test("array normalization preserves explicit file index and episode matching", async () => {
  const f = fixture([ready]);
  const hinted = await f.client.playableUrl(
    "fixture-hash",
    undefined,
    new AbortController().signal,
    { season: 1, episode: 2 },
  );
  assert.equal(hinted.ok, true);
  assert.equal(hinted.data.url, links[1].link);
  const explicit = await f.client.playableUrl("fixture-hash", 1, new AbortController().signal, {
    season: 1,
    episode: 2,
  });
  assert.equal(explicit.ok, true);
  assert.equal(explicit.data.url, links[1].link);
  const movie = await f.client.playableUrl("fixture-hash", 1, new AbortController().signal);
  assert.equal(movie.ok, true);
  assert.equal(movie.data.url, links[1].link);
});

test("a file index naming another episode falls through to the episode match", async () => {
  const f = fixture([ready]);
  const result = await f.client.playableUrl("fixture-hash", 0, new AbortController().signal, {
    season: 1,
    episode: 2,
  });
  assert.equal(result.ok, true);
  assert.equal(result.data.url, links[1].link);
});

test("a missing episode is reported instead of unlocking the largest file", async () => {
  const f = fixture([ready]);
  const result = await f.client.playableUrl("fixture-hash", 0, new AbortController().signal, {
    season: 2,
    episode: 5,
  });
  assert.equal(result.ok, false);
  assert.equal(result.code, "episode-unconfirmed");
  assert.equal(
    f.requests.some((url) => url.pathname.endsWith("/link/unlock")),
    false,
  );
});

const folder = (name: string, e: unknown[]) => ({ n: name, e });

test("the episode is found in the folders where the torrent came without its files", async () => {
  const f = fixture({ id: 42, statusCode: 4 }, [
    { id: "99", files: [{ ...files[1], l: "https://fixture.invalid/wrong" }] },
    { id: "42", files: [folder("Show", [folder("Season 1", files), { n: "empty.txt" }])] },
  ]);
  const result = await f.client.playableUrl("fixture-hash", null, new AbortController().signal, {
    season: 1,
    episode: 2,
  });
  assert.equal(result.ok, true);
  assert.equal(result.data.url, links[1].link);
  assert.equal(f.bodies[2], "id[]=42");
});

test("a torrent whose files are refused says why", async () => {
  const f = fixture(
    [{ id: 42, statusCode: 4 }],
    [{ id: "42", error: { code: "MAGNET_INVALID_ID" } }],
  );
  const result = await f.client.playableUrl(
    "fixture-hash",
    undefined,
    new AbortController().signal,
  );
  assert.equal(result.ok, false);
  assert.equal(result.code, "MAGNET_INVALID_ID");
});

test("the library knows the files of what is ready, and asks for nothing where nothing is", async () => {
  const f = fixture(
    [
      { id: 1, filename: "Film", size: 9, hash: "ABCD", statusCode: 4 },
      { id: 2, filename: "Coming", statusCode: 1 },
      { id: 3, filename: "Show", statusCode: 4 },
    ],
    [
      { id: "3", files: [folder("Show", files)] },
      { id: "1", files: [{ n: "film.mkv", s: 9, l: "https://fixture.invalid/film" }] },
    ],
  );
  const result = await f.client.listLibrary(new AbortController().signal);
  assert.deepEqual(
    result.data.map((e: any) => [e.id, e.hash, e.files.map((x: any) => x.name)]),
    [
      ["1", "abcd", ["film.mkv"]],
      ["3", "", ["Show.S01E01.mkv", "Show.S01E02.mkv"]],
    ],
  );
  assert.equal(f.bodies[1], "id[]=1&id[]=3");
  const none = fixture([]);
  assert.deepEqual((await none.client.listLibrary(new AbortController().signal)).data, []);
  assert.equal(none.requests.length, 1);
});
