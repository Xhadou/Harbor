import assert from "node:assert/strict";
import test from "node:test";
import { searchSubtitles } from "../src/lib/subtitles/search.ts";

Object.defineProperty(globalThis, "window", {
  value: { location: { hostname: "example.test" } },
  configurable: true,
});

let asked = 0;

/** What an automatic search asks, with OpenSubtitles answering as given. */
async function hostsAsked(t: test.TestContext, openSubtitles: () => Response, wanted = true) {
  const urls: string[] = [];
  t.mock.method(globalThis, "fetch", async (input: RequestInfo | URL) => {
    const url = decodeURIComponent(String(input));
    urls.push(url);
    if (url.includes("opensubtitles-v3")) return openSubtitles();
    if (url.includes("/shows/")) return Response.json({ shows: [{ id: "show" }] });
    if (url.includes("/subtitles/get/show/")) {
      return Response.json({
        matchingSubtitles: [
          { subtitleId: "g", completed: true, language: "English", downloadUri: "/subtitles/g" },
        ],
      });
    }
    return Response.json({ data: [] });
  });
  // The sources remember what they found, so each search is for another show.
  asked += 1;
  const found = await searchSubtitles(
    {
      type: "series",
      imdbId: `tt100000${asked}`,
      title: `Show ${asked}`,
      season: 1,
      episode: 2,
      langs: ["en"],
    },
    {
      providers: { addons: false, opensubtitles: wanted, wyzie: false },
      preferredLangs: ["en"],
    },
  );
  return {
    found,
    podnapisi: urls.some((u) => u.includes("podnapisi")),
    gestdown: urls.some((u) => u.includes("gestdown")),
  };
}

test("when OpenSubtitles doesn't answer, the sources without a key are asked", async (t) => {
  const r = await hostsAsked(t, () => new Response("", { status: 503 }));
  assert.equal(r.podnapisi, true);
  assert.equal(r.gestdown, true);
  assert.deepEqual(
    r.found.map((s) => s.source),
    ["gestdown"],
  );
});

test("a connection that breaks counts as no answer", async (t) => {
  const r = await hostsAsked(t, () => {
    throw new TypeError("network");
  });
  assert.equal(r.gestdown, true);
});

test("finding nothing is an answer", async (t) => {
  const r = await hostsAsked(t, () => Response.json({ subtitles: [] }));
  assert.deepEqual(r, { found: [], podnapisi: false, gestdown: false });
});

test("nobody is asked in place of OpenSubtitles when it is switched off", async (t) => {
  const r = await hostsAsked(t, () => new Response("", { status: 503 }), false);
  assert.deepEqual(r, { found: [], podnapisi: false, gestdown: false });
});
