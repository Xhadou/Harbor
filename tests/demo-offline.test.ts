import assert from "node:assert/strict";
import test from "node:test";
import { stayOffline } from "../src/lib/demo/network.ts";

// The demo build is signed in to an account that doesn't exist and must reach no service.
const reached: string[] = [];
const page = {
  location: { href: "http://tauri.localhost/", origin: "http://tauri.localhost" },
  fetch: async (input: RequestInfo | URL) => {
    reached.push(`page ${String(input)}`);
    return new Response("own file");
  },
  __TAURI_INTERNALS__: {
    invoke: async (cmd: string) => void reached.push(`native ${cmd}`),
  },
} as unknown as Window & typeof globalThis;
Object.assign(globalThis, { window: page });
stayOffline();

test("the page's requests are answered here or refused, and only its own files are fetched", async () => {
  const get = async (url: string, init?: RequestInit) => {
    const res = await page.fetch(url, init);
    return { status: res.status, body: await res.text() };
  };
  const films = await get("https://v3-cinemeta.strem.io/catalog/movie/top.json");
  assert.equal(JSON.parse(films.body).metas.length, 26);
  assert.doesNotMatch(films.body, /https?:\/\/(?!www\.w3\.org)/);
  assert.equal((await get("https://api.themoviedb.org/3/movie/1")).status, 404);
  assert.equal((await get("/api-proxy/www.youtube.com/feed")).status, 404);
  assert.deepEqual(reached, []);
  await get("/awards/list.json");
  await get("data:text/plain,x");
  assert.deepEqual(reached.splice(0), ["page /awards/list.json", "page data:text/plain,x"]);
});

test("the native side is asked for the window and for nothing that could go out", async () => {
  const { invoke } = page.__harborDemo!;
  const reply = (await invoke("harbor_fetch", {
    args: { url: "https://api.strem.io/api/datastoreGet", body: '{"collection":"libraryItem"}' },
  })) as { ok: boolean; body: string };
  assert.ok(reply.ok && JSON.parse(reply.body).result.length > 0);

  const refused = [
    "app_update_check",
    "download_start",
    "plugin:http|fetch",
    "plugin:opener|open_url",
    "plugin:shell|open",
    "plugin:updater|download",
    "plugin:webview|create_webview_window",
    "plugin:window|create",
    "plugin:fs|write_file",
    "secrets_read",
    "secrets_write",
    "mac_native_dock_save",
  ];
  for (const cmd of refused) await assert.rejects(invoke(cmd), /refused by the demo build/, cmd);
  assert.deepEqual(reached, []);

  const allowed = [
    "harbor_page_started",
    "plugin:event|listen",
    "plugin:window|set_title",
    "mac_native_sidebar_set",
  ];
  for (const cmd of allowed) await invoke(cmd);
  assert.deepEqual(
    reached.splice(0),
    allowed.map((cmd) => `native ${cmd}`),
  );
});

test("a native command gets through on Windows, where it is sent as a web request", async () => {
  await page.fetch("http://ipc.localhost/plugin%3Awindow%7Cset_title", { method: "POST" });
  assert.deepEqual(reached.splice(0), ["page http://ipc.localhost/plugin%3Awindow%7Cset_title"]);
  for (const url of ["http://ipc.localhost.example.com/x", "http://localhost/x"]) {
    assert.equal((await page.fetch(url)).status, 404, url);
  }
  assert.deepEqual(reached, []);
});
