import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import * as rateLimit from "../src/lib/social/rate-limit.ts";

type Presence = typeof import("../src/lib/social/presence.ts");

/** The real presence module with a recorded network edge and a fake clock for its timers. */
function harness(answer: (call: number) => Response) {
  const sent: Array<{ at: number; presence: string }> = [];
  let clock = 0;
  let nextId = 1;
  const timers = new Map<number, { at: number; fn: () => void }>();
  const realNow = Date.now;
  const realSetTimeout = globalThis.setTimeout;
  const realClearTimeout = globalThis.clearTimeout;
  Date.now = () => clock;
  globalThis.setTimeout = ((fn: () => void, ms = 0) => {
    const id = nextId++;
    timers.set(id, { at: clock + ms, fn });
    return id;
  }) as unknown as typeof setTimeout;
  globalThis.clearTimeout = ((id: number) => void timers.delete(id)) as typeof clearTimeout;
  let author: { id: string } | null = { id: "a" };
  const authorListeners = new Set<() => void>();
  const dependencies: Record<string, unknown> = {
    react: { useEffect: () => {}, useState: () => [] },
    "@/lib/safe-fetch": {
      safeFetch: async (_url: string, init: { body: string }) => {
        sent.push({ at: clock, presence: JSON.parse(init.body).presence });
        return answer(sent.length);
      },
    },
    "@/lib/theme-auth": {
      authToken: () => (author ? "token" : null),
      currentAuthor: () => author,
      subscribeAuthor: (fn: () => void) => {
        authorListeners.add(fn);
        return () => authorListeners.delete(fn);
      },
    },
    "@/lib/config/endpoints": { HARBOR_API_BASE: "https://example.test" },
    "./rate-limit": rateLimit,
  };
  const code = ts.transpileModule(
    readFileSync(new URL("../src/lib/social/presence.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const module = { exports: {} as Presence };
  new Function("require", "module", "exports", "localStorage", code)(
    (id: string) => {
      assert.ok(id in dependencies, `unexpected import ${id}`);
      return dependencies[id];
    },
    module,
    module.exports,
    { getItem: () => null, setItem: () => {} },
  );
  return {
    presence: module.exports,
    sent,
    advance: async (ms: number) => {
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
    },
    pendingTimers: () => timers.size,
    setAuthor: (next: { id: string } | null) => {
      author = next;
      for (const fn of authorListeners) fn();
    },
    done: () => {
      Date.now = realNow;
      globalThis.setTimeout = realSetTimeout;
      globalThis.clearTimeout = realClearTimeout;
    },
  };
}

const flush = () => new Promise((resolve) => setImmediate(resolve));

test("a 429 on a status change backs off for Retry-After and then sends the latest status once", async () => {
  const h = harness((call) =>
    call === 1
      ? new Response("{}", { status: 429, headers: { "Retry-After": "120" } })
      : new Response("{}", { status: 200 }),
  );
  try {
    h.presence.setStatus("away");
    await flush();
    assert.deepEqual(h.sent, [{ at: 0, presence: "away" }]);

    // Changing it again inside the wait sends nothing; the latest is what goes out afterwards.
    await h.advance(30_000);
    h.presence.setStatus("dnd");
    await flush();
    assert.equal(h.sent.length, 1);

    await h.advance(90_000 - 1);
    assert.equal(h.sent.length, 1);
    await h.advance(1);
    assert.deepEqual(h.sent.at(-1), { at: 120_000, presence: "dnd" });
    assert.equal(h.sent.length, 2);
    await h.advance(60 * 60_000);
    assert.equal(h.sent.length, 2, "nothing more is sent once it went through");
    assert.equal(h.pendingTimers(), 0);
  } finally {
    h.done();
  }
});

test("a status change that is not rate limited is sent at once and leaves no timer", async () => {
  const h = harness(() => new Response("{}", { status: 200 }));
  try {
    h.presence.setStatus("away");
    await flush();
    assert.equal(h.sent.length, 1);
    assert.equal(h.pendingTimers(), 0);
  } finally {
    h.done();
  }
});

const limitedFirst = (call: number) =>
  call === 1
    ? new Response("{}", { status: 429, headers: { "Retry-After": "120" } })
    : new Response("{}", { status: 200 });

test("signing out drops the status retry and the wait", async () => {
  const h = harness(limitedFirst);
  try {
    h.presence.setStatus("away");
    await flush();
    assert.equal(h.pendingTimers(), 1);
    h.setAuthor(null);
    assert.equal(h.pendingTimers(), 0);
    await h.advance(60 * 60_000);
    assert.equal(h.sent.length, 1, "nothing is sent for the account that left");
  } finally {
    h.done();
  }
});

test("a different account's status change is not held back by the previous account's wait", async () => {
  const h = harness(limitedFirst);
  try {
    h.presence.setStatus("away");
    await flush();
    h.setAuthor({ id: "b" });
    assert.equal(h.pendingTimers(), 0);
    h.presence.setStatus("dnd");
    await flush();
    assert.deepEqual(h.sent.at(-1), { at: 0, presence: "dnd" });
    assert.equal(h.sent.length, 2);
  } finally {
    h.done();
  }
});

test("a token refresh for the same account keeps the wait", async () => {
  const h = harness(limitedFirst);
  try {
    h.presence.setStatus("away");
    await flush();
    h.setAuthor({ id: "a" });
    assert.equal(h.pendingTimers(), 1);
    h.presence.setStatus("dnd");
    await flush();
    assert.equal(h.sent.length, 1, "still waiting");
    await h.advance(120_000);
    assert.deepEqual(h.sent.at(-1), { at: 120_000, presence: "dnd" });
  } finally {
    h.done();
  }
});
