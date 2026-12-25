import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { absentSettings } from "../src/lib/mac-chrome.ts";
import { opensLinks, setOpensLinks } from "../src/lib/windows-links.ts";

// The registry as Windows would have it: another app keeps its links when a claim fails.
function windows(ours: Record<string, boolean>, refuse = false) {
  const calls: string[] = [];
  const invoke = async <T>(command: string, args?: Record<string, unknown>): Promise<T> => {
    calls.push(command);
    const set = /^deeplink_set_(\w+)$/.exec(command);
    if (set) {
      if (refuse) throw new Error("denied");
      ours[set[1]] = args?.enabled === true;
      return undefined as T;
    }
    const asked = /^deeplink_is_(\w+)_registered$/.exec(command);
    assert.ok(asked, `unexpected ${command}`);
    return (ours[asked[1]] ?? false) as T;
  };
  return { calls, invoke };
}

test("the switch shows who opens the links, not what was asked for", async () => {
  const free = windows({ harbor: true });
  assert.equal(await opensLinks("harbor", free.invoke), true);
  assert.equal(await opensLinks("stremio", free.invoke), false);
  assert.equal(await setOpensLinks("harbor", false, free.invoke), false);
  assert.equal(await setOpensLinks("stremio", true, free.invoke), true);

  const denied = windows({}, true);
  assert.equal(await setOpensLinks("harbor", true, denied.invoke), false);
});

test("every command the page calls is one the Windows app has", async () => {
  const native = readFileSync(
    new URL("../src-tauri/src/windows_shell/links.rs", import.meta.url),
    "utf8",
  );
  const { calls, invoke } = windows({});
  for (const scheme of ["harbor", "stremio"] as const) await setOpensLinks(scheme, true, invoke);
  for (const command of calls) assert.match(native, new RegExp(`pub async fn ${command}\\(`));
});

// The setting follows the account to other computers and is on by default: applied at a start on
// Windows, it took stremio:// from Stremio.
test("starting on Windows does not apply the synced Stremio setting", () => {
  const source = readFileSync(new URL("../src/lib/settings.tsx", import.meta.url), "utf8");
  const effect = source.slice(source.indexOf("window.__harborStremioDeeplink ="));
  const guard = effect.indexOf("|| isWindowsDesktop()) return;");
  assert.ok(guard > 0 && guard < effect.indexOf('invoke("deeplink_set_stremio"'));
});

test("the harbor:// switch is found on Windows and not on a Mac", () => {
  const label = "Open harbor:// links in this app";
  assert.equal(absentSettings("windows").has(label), false);
  assert.equal(absentSettings("macos").has(label), true);
});
