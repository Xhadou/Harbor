// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readdirSync, readFileSync, statSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { join } from "node:path";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { fetchAllNotifications } from "../src/lib/social/notifications.ts";
import { notifTitle } from "../src/components/notification-center/notification-rows.tsx";
import { buildActivityFeed } from "../src/lib/social/activity-feed.ts";
import { ISSUES_URL } from "../src/lib/updater/release-links.ts";

const repo = new URL("..", import.meta.url).pathname;

function sourceFiles(dir: string): string[] {
  const out: string[] = [];
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) {
      if (name !== "locales") out.push(...sourceFiles(path));
    } else if (/\.tsx?$/.test(name)) out.push(path);
  }
  return out;
}

// The paths under /social that the account service answers (service/src/social.ts). A client
// call to any other path is a 404 that looks like a feature.
const SERVED: RegExp[] = [
  /^\/social\/activity$/,
  /^\/social\/collections\/send$/,
  /^\/social\/collections\/share\/:x(\/discard)?$/,
  /^\/social\/friends(\/pending|\/remove|\/request|\/:x\/(accept|decline))?$/,
  /^\/social\/me\/notifications(\/read)?$/,
  /^\/social\/me\/poll$/,
  /^\/social\/me\/profile$/,
  /^\/social\/report$/,
  /^\/social\/u\/me\/stats$/,
  /^\/social\/users\/search$/,
];

test("every /social path the client calls is one the service answers", () => {
  const unserved: string[] = [];
  for (const path of sourceFiles(join(repo, "src"))) {
    const source = readFileSync(path, "utf8");
    for (const match of source.matchAll(/["'`](\/social\/[^"'`]*)/g)) {
      const route = match[1].replace(/\$\{[^}]*\}/g, ":x").replace(/\?.*$/, "");
      if (!SERVED.some((re) => re.test(route))) unserved.push(`${path}: ${match[1]}`);
    }
  }
  assert.deepEqual(unserved, []);
});

test("the served paths listed here are in the service", () => {
  const service = readFileSync(join(repo, "service/src/social.ts"), "utf8");
  for (const route of [
    "/social/activity",
    "/social/collections/send",
    "/social/friends/pending",
    "/social/friends/remove",
    "/social/friends/request",
    "/social/me/notifications",
    "/social/me/notifications/read",
    "/social/me/poll",
    "/social/me/profile",
    "/social/report",
    "/social/u/me/stats",
    "/social/users/search",
  ])
    assert.ok(service.includes(`"${route}"`), `${route} is not a service route`);
});

test("notifications about removed groups, comments and diagnostics show as plain notifications", async () => {
  const kinds = ["group-added", "group-post", "comment", "diagnostics-request", "mention"];
  const real = globalThis.fetch;
  globalThis.fetch = (async () =>
    new Response(
      JSON.stringify({
        unread: kinds.length,
        notifications: kinds.map((type, i) => ({
          id: String(i),
          type,
          read: false,
          createdAt: 1000 + i,
          entityType: type === "mention" ? "group" : "group",
          entityId: "gone",
        })),
      }),
      { status: 200 },
    )) as typeof fetch;
  try {
    const { items, unread } = await fetchAllNotifications();
    assert.equal(unread, kinds.length);
    assert.equal(items.length, kinds.length);
    const t = (key: string) => key;
    for (const item of items) {
      if (item.kind === "mention") continue;
      assert.equal(notifTitle(item, t), "Notification");
    }
  } finally {
    globalThis.fetch = real;
  }
});

test("friend and collection notifications keep their own titles", async () => {
  const real = globalThis.fetch;
  globalThis.fetch = (async () =>
    new Response(
      JSON.stringify({
        unread: 2,
        notifications: [
          {
            id: "a",
            type: "friend-request",
            entityType: "friendEdge",
            entityId: "e",
            read: false,
            createdAt: 2,
          },
          {
            id: "b",
            type: "collection-share",
            entityId: "s",
            title: "Sam sent you a collection: Ghibli",
            read: false,
            createdAt: 1,
          },
        ],
      }),
      { status: 200 },
    )) as typeof fetch;
  try {
    const { items } = await fetchAllNotifications();
    const t = (key: string) => key;
    assert.deepEqual(
      items.map((item) => notifTitle(item, t)),
      ["Friend request", "A friend sent you a collection"],
    );
    assert.equal(items[0].edgeId, "e");
    assert.equal(items[1].targetId, "s");
  } finally {
    globalThis.fetch = real;
  }
});

test("the notification centre has no way to open a group or a diagnostics request", () => {
  const source = readFileSync(
    join(repo, "src/components/notification-center/notification-center.tsx"),
    "utf8",
  );
  assert.doesNotMatch(source, /open-group|diagnostics|requestOpenGroup/);
});

test("the activity the client publishes carries only what is watched", () => {
  const feed = buildActivityFeed({
    cw: [
      { id: "tt1", type: "movie", name: "One", progress: 0.95, at: 5 },
      { id: "tt2", type: "movie", name: "Two", progress: 0.2, at: 4 },
    ] as never,
    watchEvents: [{ id: "tt3", type: "movie", name: "Three", at: 6 }] as never,
  });
  // Newest first; a title watched to the end is "finished", a partly watched one "watched".
  assert.deepEqual(
    feed.map((item) => `${item.kind}:${item.metaId}`),
    ["finished:tt3", "finished:tt1", "watched:tt2"],
  );
  const published = new Set(["kind", "metaId", "mediaType", "title", "poster", "subtitle", "at"]);
  for (const item of feed) {
    for (const field of Object.keys(item)) assert.ok(published.has(field), `unexpected ${field}`);
  }
});

test("Report a Bug in the title bar menu opens the project's issue form", () => {
  assert.equal(ISSUES_URL, "https://github.com/Xhadou/Harbor/issues/new");
  const menu = readFileSync(join(repo, "src/chrome/hybrid-menu-bar.tsx"), "utf8");
  assert.match(menu, /t\("Report a Bug"\), onClick: \(\) => openUrl\(ISSUES_URL\)/);
});
