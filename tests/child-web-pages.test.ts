import assert from "node:assert/strict";
import test from "node:test";
import { flushPromises, hookHarness } from "./helpers/hook-harness.ts";
import * as pages from "../src/lib/streams/web-page.ts";

const page = { externalUrl: "https://example.com/1", tier: "1080p", cached: {}, addonId: "a" };
const file = { url: "https://example.com/film.mkv", tier: "1080p", cached: {}, addonId: "a" };
const both = { ...page, infoHash: "a".repeat(40) };

/** What a hook doesn't touch in these tests answers with nothing. */
function mocks(known: Record<string, unknown>): Record<string, any> {
  const nothing = new Proxy({}, { get: () => () => undefined });
  return new Proxy(known, { has: () => true, get: (own, name: string) => own[name] ?? nothing });
}

function press(isKid: boolean, stream: unknown, resolved: unknown = { ok: false, code: "x" }) {
  const opened: string[] = [];
  const errors: any[] = [];
  let resolving = 0;
  const hook = hookHarness(
    "src/views/play-picker/use-pick-handler.ts",
    "usePickHandler",
    mocks({
      "@/lib/streams/web-page": pages,
      "@/lib/streams/resolve": {
        shouldPreferP2pDownload: () => false,
        resolveStream: async () => {
          resolving++;
          return resolved;
        },
      },
      "@/lib/window": {
        openUrl: (url: string) => opened.push(url),
        openInAppBrowser: (url: string) => opened.push(url),
      },
      "./picker-utils": {
        isDebridFailure: () => false,
        playError: (code: string) => ({ kind: "play", code }),
      },
    }),
    { window: { setTimeout: () => 1, clearTimeout() {} } },
  );
  const set = () => {};
  hook
    .render({
      meta: { id: "tt1", type: "movie", name: "Film" },
      debrids: [],
      isCached: () => true,
      isKid,
      seasonLock: false,
      p2pAutoConsent: false,
      streamMode: "both",
      autoActive: false,
      autoAttemptIdx: 0,
      autoCandidatesLength: 0,
      autoFiredRef: { current: false },
      inviteSentRef: { current: null },
      setFailedStreams: set,
      setResolving: set,
      setAutoAttemptIdx: set,
      setAutoExhausted: set,
      setResolveError: (e: unknown) => e && errors.push(e),
    })
    .onPlay(stream);
  return flushPromises().then(() => ({ opened, errors, resolving }));
}

test("a press on a source that is only a page opens it, but not for a child", async () => {
  assert.deepEqual((await press(false, page)).opened, [page.externalUrl]);
  const child = await press(true, page);
  assert.deepEqual([child.opened, child.resolving], [[], 0]);
  // One that has a file as well plays that.
  const torrent = await press(true, both);
  assert.deepEqual([torrent.opened, torrent.resolving], [[], 1]);
});

test("a link that turns out to be a page is not opened for a child either", async () => {
  const found = { ok: false, code: "web-page", tried: [], webUrl: "https://example.com/watch" };
  assert.deepEqual((await press(false, file, found)).opened, [found.webUrl]);
  const child = await press(true, file, found);
  assert.deepEqual(child.opened, []);
  assert.equal(child.errors.at(-1).code, "external-url-only");
});

test("what is found is offered to a child without the pages", () => {
  const picker = { all: [page, file, both], primary: page, byTier: { "1080p": page } };
  const cached = { complete: true, result: { picker, rejected: [], raw: {} } };
  const offered = (kid: unknown) => {
    const hook = hookHarness(
      "src/views/play-picker/use-pipeline-result.ts",
      "usePipelineResult",
      mocks({
        "@/lib/profiles": { useActiveKid: () => kid },
        "@/lib/streams/web-page": pages,
        "@/lib/streams/plugins": { pluginCacheTokens: () => [] },
        "@/lib/picker-cache": { buildPickerConfigHash: () => "", getPickerCache: () => cached },
      }),
    );
    const args = { meta: { id: "tt1" }, streamIds: ["tt1"], addons: [], debrids: [], settings: {} };
    hook.render(args);
    return hook.render(args).result.picker;
  };
  assert.deepEqual(offered(null), picker);
  const child = offered({ age: 7 });
  assert.deepEqual(child.all, [file, both]);
  assert.equal(child.primary, file);
  assert.equal(child.byTier["1080p"], file);
});
