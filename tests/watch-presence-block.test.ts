import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import * as gate from "../src/lib/social/presence-gate.ts";
import * as rateLimit from "../src/lib/social/rate-limit.ts";

type ActivityState = { playback?: Record<string, unknown>; party?: { size: number } };

/**
 * The real watch-presence module with the real gate, on a fake clock and fake timers. Only the
 * network edge, the sign-in state and the activity feed are stand-ins.
 */
function mount(answer: (call: number) => Promise<void>) {
  let clock = 1_000_000;
  let nextId = 1;
  const timers = new Map<number, { at: number; fn: () => void }>();
  const realNow = Date.now;
  const realWindow = (globalThis as { window?: unknown }).window;
  Date.now = () => clock;
  (globalThis as { window?: unknown }).window = {
    setTimeout: (fn: () => void, ms = 0) => {
      const id = nextId++;
      timers.set(id, { at: clock + ms, fn });
      return id;
    },
    clearTimeout: (id: number) => void timers.delete(id),
    setInterval: () => nextId++,
    clearInterval: () => {},
  };
  const sent: Array<{ at: number; watching: { title?: string } | null }> = [];
  let author: object | null = { id: "a" };
  const authorListeners = new Set<() => void>();
  let onActivity: ((state: ActivityState) => void) | null = null;
  let effect: (() => void | (() => void)) | null = null;
  const dependencies: Record<string, unknown> = {
    react: {
      useEffect: (fn: () => void | (() => void)) => {
        effect = fn;
      },
    },
    "@/lib/discord/presence": {
      subscribeActivity: (fn: typeof onActivity) => {
        onActivity = fn;
        return () => {};
      },
    },
    "./client": {
      socialPatch: async (_path: string, body: { watching: { title?: string } | null }) => {
        sent.push({ at: clock, watching: body.watching });
        await answer(sent.length);
      },
    },
    "@/lib/theme-auth": {
      currentAuthor: () => author,
      isAccountOwnerProfile: () => true,
      subscribeAuthor: (fn: () => void) => {
        authorListeners.add(fn);
        return () => authorListeners.delete(fn);
      },
    },
    "@/lib/settings": { useSettings: () => ({ settings: { shareWatchPresence: true } }) },
    "./presence-gate": gate,
    "./rate-limit": rateLimit,
  };
  const code = ts.transpileModule(
    readFileSync(new URL("../src/lib/social/watch-presence.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const module = { exports: {} as { useWatchShare: () => void } };
  new Function("require", "module", "exports", code)(
    (id: string) => {
      assert.ok(id in dependencies, `unexpected import ${id}`);
      return dependencies[id];
    },
    module,
    module.exports,
  );
  module.exports.useWatchShare();
  (effect as unknown as () => void)();
  const advance = async (ms: number) => {
    const target = clock + ms;
    for (;;) {
      const due = [...timers.entries()]
        .filter(([, t]) => t.at <= target)
        .sort((a, b) => a[1].at - b[1].at)[0];
      if (!due) break;
      timers.delete(due[0]);
      clock = Math.max(clock, due[1].at);
      due[1].fn();
      await new Promise((resolve) => setImmediate(resolve));
    }
    clock = target;
  };
  const playing = (title: string): ActivityState => ({
    playback: {
      title,
      paused: false,
      positionSec: 10,
      durationSec: 7200,
      metaId: "tt1",
      metaType: "movie",
    },
  });
  return {
    sent,
    // The activity feed reports a change; the module's debounce sends it 2.5 s later.
    report: async (state: ActivityState) => {
      onActivity!(state);
      await advance(2500);
    },
    advance,
    pendingTimers: () => timers.size,
    signOut: () => {
      author = null;
      for (const fn of authorListeners) fn();
    },
    playing,
    done: () => {
      Date.now = realNow;
      (globalThis as { window?: unknown }).window = realWindow;
    },
  };
}

const limited = (retryAfterMs: number) =>
  Object.assign(new Error("rate limited"), { status: 429, retryAfterMs });

test("a stop that was rate limited is sent once the wait is over, not lost", async () => {
  const h = mount(async (call) => {
    if (call === 2) throw limited(120_000);
  });
  try {
    await h.report(h.playing("A Film"));
    assert.equal(h.sent.length, 1);
    await h.report({});
    assert.equal(h.sent.length, 2, "the stop went out and was refused");
    await h.advance(120_000 - 1);
    assert.equal(h.sent.length, 2, "nothing while the wait lasts");
    await h.advance(1);
    assert.equal(h.sent.length, 3);
    assert.equal(h.sent[2].watching, null, "friends stop seeing the film");
    await h.advance(60 * 60_000);
    assert.equal(h.sent.length, 3, "sent once, no loop");
    assert.equal(h.pendingTimers(), 0);
  } finally {
    h.done();
  }
});

test("a stop while an earlier update is held back goes out when the hold ends", async () => {
  const h = mount(async (call) => {
    if (call === 1) throw limited(120_000);
  });
  try {
    await h.report(h.playing("A Film"));
    assert.equal(h.sent.length, 1, "refused");
    await h.advance(30_000);
    await h.report({});
    assert.equal(h.sent.length, 1, "the gate holds the stop back");
    await h.advance(120_000);
    assert.equal(h.sent.length, 2);
    assert.equal(h.sent[1].watching, null);
    assert.ok(h.sent[1].at >= 1_000_000 + 2500 + 120_000);
    await h.advance(60 * 60_000);
    assert.equal(h.sent.length, 2);
  } finally {
    h.done();
  }
});

test("what goes out at the end of the hold is the state as it is then", async () => {
  const h = mount(async (call) => {
    if (call === 1) throw limited(120_000);
  });
  try {
    await h.report(h.playing("First"));
    await h.report(h.playing("Second"));
    await h.advance(120_000);
    assert.equal(h.sent.length, 2);
    assert.equal(h.sent[1].watching?.title, "Second");
  } finally {
    h.done();
  }
});

test("signing out cancels the pending send", async () => {
  const h = mount(async (call) => {
    if (call === 2) throw limited(120_000);
  });
  try {
    await h.report(h.playing("A Film"));
    await h.report({});
    assert.equal(h.sent.length, 2);
    h.signOut();
    assert.equal(h.pendingTimers(), 0);
    await h.advance(60 * 60_000);
    assert.equal(h.sent.length, 2);
  } finally {
    h.done();
  }
});
