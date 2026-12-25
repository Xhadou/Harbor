import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

type Session = typeof import("../src/lib/media-session");
type Call = { command: string; args?: Record<string, unknown> };
const settle = () => new Promise<void>((resolve) => setImmediate(resolve));

function deferred<T>() {
  let resolve!: (value: T) => void;
  let reject!: (reason: Error) => void;
  const promise = new Promise<T>((yes, no) => {
    resolve = yes;
    reject = no;
  });
  return { promise, resolve, reject };
}

function fixture(
  options: {
    focused?: boolean;
    native?: boolean;
    invoke?: (call: Call) => Promise<unknown>;
  } = {},
) {
  const calls: Call[] = [];
  let locked = false;
  let now = 1000;
  const mocks: Record<string, unknown> = {
    "@tauri-apps/api/core": {
      invoke: (command: string, args?: Record<string, unknown>) => {
        const call = { command, args };
        calls.push(call);
        return options.invoke?.(call) ?? Promise.resolve();
      },
    },
    "@/lib/media-session-windows": { refusesMediaKey: () => false, staleOnWindows: () => false },
    "@/lib/player/interaction-lock": { isPlayerInteractionLocked: () => locked },
  };
  const source = readFileSync(new URL("../src/lib/media-session.ts", import.meta.url), "utf8");
  const compiled = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const exports = {} as Session;
  new Function("require", "exports", "window", "document", "Date", compiled)(
    (id: string) => {
      assert.ok(id in mocks, id);
      return mocks[id];
    },
    exports,
    options.native === false ? {} : { __TAURI_INTERNALS__: {} },
    { hasFocus: () => options.focused ?? true },
    { now: () => now },
  );
  return {
    ...exports,
    calls,
    advance: (ms = 1000) => {
      now += ms;
    },
    lock: (value: boolean) => {
      locked = value;
    },
  };
}

test("paused music stays published with metadata and seeking intact", async () => {
  const h = fixture();
  h.updateMediaControls(false, "Track", "Artist", null, 180, 12, 0.6, "music", "Album");
  await settle();
  h.updateMediaControls(
    false,
    "Next track",
    "Another artist",
    null,
    200,
    20,
    0.7,
    "music",
    "Next album",
  );
  h.notifyMediaSeeked(35);
  await settle();
  assert.deepEqual(
    h.calls.map((call) => call.command),
    ["media_controls_update", "media_controls_update", "media_controls_seeked"],
  );
  assert.equal(h.calls[1].args?.title, "Next track");
  assert.equal(h.calls[1].args?.album, "Next album");
  assert.equal(h.calls[2].args?.positionSec, 35);
});

test("explicitly clearing a session withdraws it once", async () => {
  const h = fixture();
  h.updateMediaControls(false, "Old session", "", null, 90, 10, 0.5, "music");
  h.clearMediaControls();
  await settle();
  assert.deepEqual(
    h.calls.map((call) => call.command),
    ["media_controls_update", "media_controls_clear"],
  );
});

test("explicit clear waits for a pending update and a failed update does not block future sessions", async () => {
  const first = deferred<void>();
  let count = 0;
  const h = fixture({ invoke: () => (++count === 1 ? first.promise : Promise.resolve()) });
  h.updateMediaControls(false, "Old", "", null, 90, 10, 0.5, "music");
  await settle();
  h.clearMediaControls();
  await settle();
  assert.equal(h.calls.length, 1, "native clear waits for the in-flight update");
  first.reject(new Error("Native update failed"));
  await settle();
  assert.equal(h.calls[1].command, "media_controls_clear");
  h.updateMediaControls(false, "New", "", null, 90, 20, 0.5, "music");
  await settle();
  assert.equal(h.calls[2].command, "media_controls_update");
  assert.equal(h.calls[2].args?.title, "New");
});

test("paused native sessions publish while unfocused and web controls stay local", async () => {
  const h = fixture({ focused: false });
  h.updateMediaControls(false, "Track", "");
  await settle();
  assert.equal(h.calls[0].command, "media_controls_update");
  assert.equal(h.mediaKeyGate(), true);
  const web = fixture({ native: false, focused: false });
  web.updateMediaControls(false, "Track", "");
  await settle();
  assert.equal(web.calls.length, 0);
  assert.equal(web.mediaKeyGate(), true);
});

test("metadata/clock deduplication and media-key debounce", async () => {
  const h = fixture();
  h.updateMediaControls(true, "Track", "", null, 180, 10);
  h.advance();
  h.updateMediaControls(true, "Track", "", null, 180, 11);
  await settle();
  assert.equal(h.calls.length, 1);
  assert.equal(h.mediaKeyGate(), true);
  assert.equal(h.mediaKeyGate(), false);
  h.lock(true);
  h.advance();
  assert.equal(h.mediaKeyGate(), false, "a locked player declines media keys");
  h.lock(false);
  h.updateMediaControls(true, "Track", "", null, 180, 50);
  await settle();
  assert.equal(h.calls.length, 2, "a seek still updates the native position");
});

test("music metadata reaches native controls and ordinary clock ticks are deduplicated", async () => {
  const h = fixture();
  const art = "https://example.com/album.jpg";
  h.updateMediaControls(true, "Track", "Artist", art, 200, 10, 0.5, "music", "Album");
  await settle();
  assert.equal(h.calls[0].args?.mediaType, "music");
  assert.equal(h.calls[0].args?.album, "Album");
  assert.equal(h.calls[0].args?.artUrl, art);
  assert.equal(h.calls[0].args?.durationSec, 200);
  assert.equal(h.calls[0].args?.positionSec, 10);

  h.advance(4_000);
  h.updateMediaControls(true, "Track", "Artist", art, 200, 14, 0.5, "music", "Album");
  h.advance(1_100);
  h.updateMediaControls(true, "Track", "Artist", art, 200, 15.1, 0.5, "music", "Album");
  await settle();
  assert.equal(h.calls.length, 1, "ordinary clock ticks are deduplicated");

  h.updateMediaControls(true, "Track", "Artist", art, 200, 15.1, 0.5, "music", "New Album");
  await settle();
  assert.equal(h.calls[1].args?.album, "New Album");

  h.updateMediaControls(true, "Film", "Episode", null, 200, 15.1, 0.5);
  await settle();
  assert.equal(h.calls[2].args?.mediaType, "video", "video retains its own media type");
  assert.equal(h.calls[2].args?.album, null);
});

test("terminal video snapshots clear the session and late clock ticks cannot reopen it", () => {
  const source = readFileSync(new URL("../src/views/player.tsx", import.meta.url), "utf8");
  const tree = ts.createSourceFile(
    "player.tsx",
    source,
    ts.ScriptTarget.Latest,
    true,
    ts.ScriptKind.TSX,
  );
  let effect: ts.ArrowFunction | undefined;
  const visit = (node: ts.Node) => {
    if (ts.isCallExpression(node) && node.expression.getText(tree) === "useEffect") {
      const callback = node.arguments[0];
      if (
        ts.isArrowFunction(callback) &&
        callback.body.getText(tree).includes("updateMediaControls(")
      )
        effect = callback;
    }
    ts.forEachChild(node, visit);
  };
  visit(tree);
  assert.ok(effect);
  const output = ts.transpileModule(`exports.run = ${effect.getText(tree)}`, {
    compilerOptions: { target: ts.ScriptTarget.ES2022 },
  }).outputText;
  for (const status of ["idle", "ended", "error", "paused", "playing"]) {
    const snap = { status, firstFrameReady: true, positionSec: 20, volume: 0.8, durationSec: 100 };
    const updates: unknown[][] = [];
    let clears = 0;
    let tick: (() => void) | undefined;
    const scope = {
      snap,
      snapRef: { current: snap },
      src: { meta: { name: "Film" } },
      clearMediaControls: () => {
        clears++;
      },
      updateMediaControls: (...args: unknown[]) => updates.push(args),
      getPlaybackPosition: () => 20,
      subscribePlaybackClock: (callback: () => void) => {
        tick = callback;
        return () => {};
      },
    };
    const exports = {} as { run: () => void };
    new Function(...Object.keys(scope), "exports", output)(...Object.values(scope), exports);
    exports.run();
    if (["idle", "ended", "error"].includes(status)) {
      assert.equal(clears, 1);
      assert.equal(updates.length, 0);
      assert.equal(tick, undefined);
    } else {
      assert.equal(updates.length, 1);
      snap.status = "ended";
      tick?.();
      assert.equal(clears, 1);
      assert.equal(updates.length, 1);
    }
  }
});
