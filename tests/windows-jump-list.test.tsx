// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";
import { createRoot } from "react-dom/client";

const dom = new JSDOM("<html dir='ltr'><body><div id='root'></div></body></html>", {
  url: "http://localhost/",
  pretendToBeVisual: true,
});
type Call = { command: string; args: any };
const calls: Call[] = [];
const callbacks: ((event: unknown) => void)[] = [];
Object.assign(dom.window, {
  __TAURI_OS_PLUGIN_INTERNALS__: { platform: "windows" },
  __TAURI_EVENT_PLUGIN_INTERNALS__: { unregisterListener: () => {} },
  __TAURI_INTERNALS__: {
    metadata: { currentWindow: { label: "main" }, currentWebview: { label: "main" } },
    transformCallback: (callback: (event: unknown) => void) => callbacks.push(callback) - 1,
    invoke: async (command: string, args: unknown) => {
      calls.push({ command, args });
      return command === "plugin:event|listen" ? 1 : null;
    },
  },
});
Object.assign(globalThis, {
  window: dom.window,
  document: dom.window.document,
  localStorage: dom.window.localStorage,
  CustomEvent: dom.window.CustomEvent,
  HTMLElement: dom.window.HTMLElement,
  IS_REACT_ACT_ENVIRONMENT: true,
});

const { saveQuitMenu, useDockMenuState } = await import("../src/chrome/mac/native-dock-state.ts");
const { onNativeEvent } = await import("../src/chrome/mac/native-events.ts");
const { startJumpList } = await import("../src/chrome/windows/jump-list.ts");
const { setDockRecent } = await import("../src/lib/dock-menu.ts");
const { CompanionProfilesProvider } = await import("../src/lib/profiles.tsx");

const profile = (id: string, passwordHash: string | null) => ({
  id,
  name: id,
  avatar: null,
  color: "sky",
  isPrimary: id === "open",
  shareStremioWith: null,
  passwordHash,
  hideContent: null,
  lockedTabs: null,
  kid: null,
  createdAt: 1,
});

/** The menu the taskbar is given while this profile is the one in use. */
async function menuFor(activeId: string) {
  dom.window.localStorage.setItem(
    "harbor.profiles.v1",
    JSON.stringify({ profiles: [profile("open", null), profile("locked", "hash")], activeId }),
  );
  calls.length = 0;
  const Menu = () => {
    useDockMenuState(false);
    return null;
  };
  const root = createRoot(dom.window.document.getElementById("root")!);
  await React.act(async () =>
    root.render(
      <CompanionProfilesProvider>
        <Menu />
      </CompanionProfilesProvider>,
    ),
  );
  const saved = () => calls.filter((call) => call.command === "windows_jump_list_set");
  for (let i = 0; i < 60 && saved().length === 0; i++)
    await React.act(() => new Promise((resolve) => setTimeout(resolve, 100)));
  await React.act(async () => root.unmount());
  return saved().map((call) => JSON.parse(call.args.payload));
}

test("the taskbar's menu lists titles, and only Search and Settings behind a PIN", async () => {
  const film = { id: "tt1", title: "A film" };
  setDockRecent([film]);
  const rest = { recentTitle: "Continue Watching", search: "Search", settings: "Settings" };
  assert.deepEqual(await menuFor("open"), [{ profileId: "open", recent: [film], ...rest }]);
  assert.deepEqual(await menuFor("locked"), [{ profileId: "locked", recent: [], ...rest }]);
  assert.ok(!calls.some((call) => call.command.startsWith("mac_native")));
});

test("a choice from the taskbar's menu reaches whoever hears the Dock's", async () => {
  const heard: unknown[] = [];
  const off = onNativeEvent("dock", (choice) => heard.push(choice));
  callbacks.length = 0;
  const stop = startJumpList();
  await new Promise((resolve) => setTimeout(resolve, 0));
  const choice = { action: "resume", id: "tt1", profileId: "open" };
  callbacks[0]?.({ event: "mac-native://dock", id: 1, payload: choice });
  assert.deepEqual(heard, [choice]);
  stop();
  off();
});

// The sign-in page asks for this once nobody is signed in (account-gate.tsx).
test("clearing the menu for a sign-out reaches the taskbar", () => {
  calls.length = 0;
  saveQuitMenu({ recentTitle: "", recent: [] });
  assert.deepEqual(
    calls.map(({ command, args }) => [command, JSON.parse(args.payload)]),
    [["windows_jump_list_set", { recentTitle: "", recent: [] }]],
  );
});
