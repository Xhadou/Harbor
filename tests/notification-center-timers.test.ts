import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import { JSDOM } from "jsdom";
import * as React from "react";
import { createRoot } from "react-dom/client";
import * as poll from "../src/lib/social/notification-poll.ts";

const MIN = 60_000;

/**
 * The real hook with the real poll module, on a fake clock and fake timers. Only the network
 * edge, the sign-in state and the stores around the hook are stand-ins.
 */
async function mount(routes: { poll: (path: string) => Response }) {
  const dom = new JSDOM("<!doctype html><div id='app'></div>");
  const win = dom.window as unknown as Window & typeof globalThis;
  let clock = 1_000_000;
  let nextId = 1;
  const timers = new Map<number, { at: number; fn: () => void }>();
  win.setTimeout = ((fn: () => void, ms = 0) => {
    const id = nextId++;
    timers.set(id, { at: clock + ms, fn });
    return id;
  }) as unknown as typeof win.setTimeout;
  win.clearTimeout = ((id: number) => void timers.delete(id)) as typeof win.clearTimeout;
  let hidden = false;
  let focused = true;
  Object.defineProperty(dom.window.document, "hidden", { get: () => hidden });
  dom.window.document.hasFocus = () => focused;

  const realNow = Date.now;
  const realFetch = globalThis.fetch;
  Date.now = () => clock;
  const polls: number[] = [];
  globalThis.fetch = (async (input: unknown) => {
    polls.push(clock);
    return routes.poll(new URL(String(input)).pathname.replace(/^.*(?=\/social\/)/, ""));
  }) as typeof fetch;
  Object.assign(globalThis, {
    window: dom.window,
    document: dom.window.document,
    IS_REACT_ACT_ENVIRONMENT: true,
  });

  let author: object | null = { id: "a" };
  const authorListeners = new Set<() => void>();
  const dependencies: Record<string, unknown> = {
    react: React,
    "@/lib/theme-auth": {
      currentAuthor: () => author,
      subscribeAuthor: (fn: () => void) => {
        authorListeners.add(fn);
        return () => authorListeners.delete(fn);
      },
    },
    "@/lib/profiles": { useProfiles: () => ({ activeId: "p1" }) },
    "./friends": { acceptFriend: async () => {}, declineFriend: async () => {} },
    "./notifications": { markAllNotificationsRead: async () => {} },
    "./notification-poll": poll,
    "./dismissed-notifications": {
      dismissNotifs: () => {},
      isDismissed: () => false,
      subscribeDismissed: () => () => {},
    },
    "./unread-bridge": { setUnreadCount: () => {} },
  };
  const code = ts.transpileModule(
    readFileSync(new URL("../src/lib/social/use-notification-center.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const exports: { useNotificationCenter: () => unknown } = {} as never;
  new Function("require", "exports", code)((id: string) => {
    assert.ok(id in dependencies, `unexpected import ${id}`);
    return dependencies[id];
  }, exports);
  let latest: { pending: unknown[] } = { pending: [] };
  function Fixture() {
    latest = exports.useNotificationCenter() as { pending: unknown[] };
    return null;
  }
  const root = createRoot(dom.window.document.querySelector("#app")!);
  const settle = () => React.act(async () => {});
  const advance = async (ms: number) => {
    const target = clock + ms;
    for (;;) {
      const due = [...timers.entries()]
        .filter(([, t]) => t.at <= target)
        .sort((a, b) => a[1].at - b[1].at)[0];
      if (!due) break;
      timers.delete(due[0]);
      clock = Math.max(clock, due[1].at);
      await React.act(async () => due[1].fn());
    }
    clock = target;
    await settle();
  };
  await React.act(async () => root.render(React.createElement(Fixture)));
  return {
    polls,
    pending: () => latest.pending,
    pendingTimers: () => timers.size,
    advance,
    fire: async (target: "window" | "document", type: string) =>
      React.act(async () => {
        (target === "window" ? dom.window : dom.window.document).dispatchEvent(
          new dom.window.Event(type),
        );
      }),
    setFocus: (value: boolean) => (focused = value),
    setHidden: (value: boolean) => (hidden = value),
    signOut: () =>
      React.act(async () => {
        author = null;
        for (const fn of authorListeners) fn();
      }),
    signIn: () =>
      React.act(async () => {
        author = { id: "a" };
        for (const fn of authorListeners) fn();
      }),
    unmount: () => React.act(async () => root.unmount()),
    listeners: () => authorListeners.size,
    done: () => {
      Date.now = realNow;
      globalThis.fetch = realFetch;
    },
  };
}

const ok = () =>
  new Response(JSON.stringify({ notifications: [], unread: 0, pending: [] }), { status: 200 });

test("the hook polls at once, then every two minutes while the window is in use", async () => {
  poll.forgetMissingPollRoute();
  poll.forgetPollBackoff();
  const h = await mount({ poll: ok });
  try {
    assert.equal(h.polls.length, 1);
    await h.advance(2 * MIN - 1);
    assert.equal(h.polls.length, 1);
    await h.advance(1);
    assert.equal(h.polls.length, 2);
    await h.advance(2 * MIN);
    assert.equal(h.polls.length, 3);
    assert.equal(h.pendingTimers(), 1, "one timer for the whole hook");
  } finally {
    h.done();
  }
});

test("a window that loses focus slows to the ten-minute interval", async () => {
  poll.forgetMissingPollRoute();
  poll.forgetPollBackoff();
  const h = await mount({ poll: ok });
  try {
    await h.advance(30_000);
    h.setFocus(false);
    await h.fire("window", "blur");
    await h.advance(5 * MIN);
    assert.equal(h.polls.length, 1, "no poll while it is not in use");
    await h.advance(5 * MIN);
    assert.equal(h.polls.length, 2, "the idle poll is due ten minutes after the last");
  } finally {
    h.done();
  }
});

test("coming back to the window never polls twice inside the two-minute interval", async () => {
  poll.forgetMissingPollRoute();
  poll.forgetPollBackoff();
  const h = await mount({ poll: ok });
  try {
    h.setFocus(false);
    await h.fire("window", "blur");
    await h.advance(30_000);
    h.setFocus(true);
    await h.fire("window", "focus");
    await h.fire("document", "visibilitychange");
    assert.equal(h.polls.length, 1, "refocus 30 s after a poll does not poll");
    await h.advance(90_000 - 1);
    assert.equal(h.polls.length, 1);
    await h.advance(1);
    assert.equal(h.polls.length, 2, "the next poll is two minutes after the last one");
  } finally {
    h.done();
  }
});

test("coming back after the interval has passed polls at once, once", async () => {
  poll.forgetMissingPollRoute();
  poll.forgetPollBackoff();
  const h = await mount({ poll: ok });
  try {
    h.setFocus(false);
    await h.fire("window", "blur");
    await h.advance(5 * MIN);
    assert.equal(h.polls.length, 1);
    h.setFocus(true);
    await h.fire("window", "focus");
    await h.fire("document", "visibilitychange");
    assert.equal(h.polls.length, 2);
  } finally {
    h.done();
  }
});

test("a hidden window polls on the ten-minute interval and a focus event does not change that", async () => {
  poll.forgetMissingPollRoute();
  poll.forgetPollBackoff();
  const h = await mount({ poll: ok });
  try {
    h.setHidden(true);
    await h.fire("document", "visibilitychange");
    await h.advance(5 * MIN);
    await h.fire("window", "focus");
    assert.equal(
      h.polls.length,
      1,
      "hidden: the ten-minute interval applies and focus does not poll",
    );
    await h.advance(5 * MIN);
    assert.equal(h.polls.length, 2);
  } finally {
    h.done();
  }
});

test("a 429 holds the next poll back for the time the service asked", async () => {
  poll.forgetMissingPollRoute();
  poll.forgetPollBackoff();
  const h = await mount({
    poll: () => new Response("{}", { status: 429, headers: { "Retry-After": "300" } }),
  });
  try {
    assert.equal(h.polls.length, 1);
    await h.advance(5 * MIN - 1);
    assert.equal(h.polls.length, 1, "the two-minute timer waits out the Retry-After");
    await h.fire("window", "focus");
    assert.equal(h.polls.length, 1, "so does a refocus");
    await h.advance(1);
    assert.equal(h.polls.length, 2);
  } finally {
    poll.forgetPollBackoff();
    h.done();
  }
});

test("signing out stops the timer and the focus polling, and signing back in starts again", async () => {
  poll.forgetMissingPollRoute();
  poll.forgetPollBackoff();
  const h = await mount({ poll: ok });
  try {
    await h.signOut();
    assert.equal(h.pendingTimers(), 0);
    await h.advance(30 * MIN);
    await h.fire("window", "focus");
    await h.fire("document", "visibilitychange");
    assert.equal(h.polls.length, 1);
    await h.signIn();
    assert.equal(h.polls.length, 2);
    await h.advance(2 * MIN);
    assert.equal(h.polls.length, 3);
  } finally {
    h.done();
  }
});

test("unmounting clears the timer, the listeners and the author subscription", async () => {
  poll.forgetMissingPollRoute();
  poll.forgetPollBackoff();
  const h = await mount({ poll: ok });
  try {
    assert.equal(h.listeners(), 1);
    await h.unmount();
    assert.equal(h.pendingTimers(), 0);
    assert.equal(h.listeners(), 0);
    await h.advance(30 * MIN);
    await h.fire("window", "focus");
    assert.equal(h.polls.length, 1);
    assert.equal(h.pendingTimers(), 0);
  } finally {
    h.done();
  }
});

test("a poll whose pending call fails leaves the friend requests on screen", async () => {
  poll.forgetMissingPollRoute();
  poll.forgetPollBackoff();
  const request = { edgeId: "e1", from: { handle: "sam", alias: "Sam" }, createdAt: "2026-01-01" };
  let round = 0;
  const h = await mount({
    poll: (path) => {
      if (path === "/social/me/poll")
        return round++ === 0
          ? new Response(JSON.stringify({ notifications: [], unread: 0, pending: [request] }))
          : new Response("{}", { status: 404 });
      if (path === "/social/me/notifications")
        return new Response(JSON.stringify({ notifications: [], unread: 0 }));
      return new Response("{}", { status: 500 });
    },
  });
  try {
    assert.equal(h.pending().length, 1);
    await h.advance(2 * MIN);
    assert.equal(h.pending().length, 1, "the list from the last good poll is still shown");
  } finally {
    h.done();
  }
});

test("a poll that answers no friend requests empties the list on screen", async () => {
  poll.forgetMissingPollRoute();
  poll.forgetPollBackoff();
  const request = { edgeId: "e1", from: { handle: "sam", alias: "Sam" }, createdAt: "2026-01-01" };
  let round = 0;
  const h = await mount({
    poll: () =>
      new Response(
        JSON.stringify({ notifications: [], unread: 0, pending: round++ === 0 ? [request] : [] }),
      ),
  });
  try {
    assert.equal(h.pending().length, 1);
    await h.advance(2 * MIN);
    assert.equal(h.pending().length, 0, "an empty answer replaces the list");
  } finally {
    h.done();
  }
});
