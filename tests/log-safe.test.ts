import assert from "node:assert/strict";
import test from "node:test";
import { errorForLog, textForLog, urlForLog } from "../src/lib/log-safe.ts";

test("a guide address keeps its host and loses the login", () => {
  const shown = urlForLog("http://tv.example.com:8080/xmltv.php?username=ann&password=s3(cr)et");
  assert.equal(shown, "http://tv.example.com/xmltv.php");
});

test("an addon address loses the key in its path", () => {
  const shown = urlForLog("https://torrentio.strem.fun/torbox=abcd1234/manifest.json");
  assert.equal(shown, "torrentio.strem.fun/:id/…");
});

test("a native fetch error loses the key in the address it names", () => {
  const shown = errorForLog(
    "send: error sending request for url (https://api.themoviedb.org/3/movie/1?api_key=abcd1234)",
  );
  assert.equal(shown, "send: error sending request for url (api.themoviedb.org/3/…");
});

test("a password with brackets or quotes is not cut short", () => {
  const shown = errorForLog(
    new Error("failed (http://tv.example.com/get.php?password=a)b'c\"d&type=m3u) twice"),
  );
  assert.equal(shown, "Error: failed (http://tv.example.com/get.php twice");
});

test("an error without an address is left as it is", () => {
  assert.equal(errorForLog(new TypeError("Failed to fetch")), "TypeError: Failed to fetch");
  assert.equal(errorForLog("timeout after 30000 ms"), "timeout after 30000 ms");
});

test("only a line of the app's own code keeps its address", (t) => {
  Object.assign(globalThis, { location: new URL("http://tauri.localhost/") });
  t.after(() => Reflect.deleteProperty(globalThis, "location"));
  const own = "at play (http://tauri.localhost/assets/index-Ab12.js:12:345)";
  assert.equal(textForLog(own), own);
  assert.equal(
    textForLog("at http://tauri.localhost/src/app.tsx?t=17:3:9"),
    "at http://tauri.localhost/src/app.tsx:3:9",
  );
  for (const other of [
    "http://tauri.localhost/proxy?api_key=abcd1234:1:2",
    "http://tauri.localhost.example.com/abcd1234.js:1:2",
    "https://addon.example.com/abcd1234/index.js:1:2",
  ])
    assert.ok(!textForLog(other).includes("abcd1234"), other);
});
