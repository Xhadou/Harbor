import assert from "node:assert/strict";
import test from "node:test";
import { JSDOM } from "jsdom";

const dom = new JSDOM("<!doctype html><body></body>", { url: "http://localhost/" });
dom.window.localStorage.setItem("dev.os", "windows");
Object.assign(globalThis, {
  window: dom.window,
  document: dom.window.document,
  localStorage: dom.window.localStorage,
  KeyboardEvent: dom.window.KeyboardEvent,
});
dom.window.document.hasFocus = () => true;

const { effectiveBinding, findHotkeyMatch, formatBindingForDisplay } =
  await import("../src/lib/hotkeys.ts");
const { menuKeyAction, MENU_KEYS } = await import("../src/chrome/windows/menu-keys.ts");

const press = (key: string, mods: KeyboardEventInit = {}) =>
  new dom.window.KeyboardEvent("keydown", { key, ...mods });
const ctrl = (key: string) => press(key, { ctrlKey: true });

test("Ctrl+, opens Settings", () => {
  assert.equal(findHotkeyMatch(ctrl(","), {}, "Global"), "globalSettingsOpen");
  assert.equal(findHotkeyMatch(ctrl("s"), {}, "Global"), null);
  assert.equal(formatBindingForDisplay(effectiveBinding("globalSettingsOpen", {})), "Ctrl + ,");
});

test("a shortcut the person changed is kept", () => {
  const mine = { globalSettingsOpen: "ctrl+s" };
  assert.equal(findHotkeyMatch(ctrl("s"), mine, "Global"), "globalSettingsOpen");
  assert.equal(findHotkeyMatch(ctrl(","), mine, "Global"), null);
  // Their own Ctrl+, wins over the new default.
  const other = { playerMute: "ctrl+," };
  assert.equal(findHotkeyMatch(ctrl(","), other, "Global"), null);
  assert.equal(findHotkeyMatch(ctrl(","), other, "Player"), "playerMute");
});

test("the Mac menu's keys work with Ctrl", () => {
  assert.equal(menuKeyAction(ctrl("r"), {}), "reload");
  assert.equal(menuKeyAction(press("F5"), {}), "reload");
  assert.equal(menuKeyAction(ctrl("f"), {}), "find");
  assert.equal(menuKeyAction(ctrl("b"), {}), "toggle-sidebar");
  assert.equal(menuKeyAction(press("ArrowLeft", { altKey: true }), {}), "back");
  assert.equal(menuKeyAction(press("r"), {}), null);
  assert.equal(menuKeyAction(press("ArrowLeft"), {}), null);
});

test("the menu's keys work on a layout without Latin letters", () => {
  const russian = (key: string, code: string, mods: KeyboardEventInit = { ctrlKey: true }) =>
    press(key, { code, ...mods });
  assert.equal(menuKeyAction(russian("а", "KeyF"), {}), "find");
  assert.equal(menuKeyAction(russian("к", "KeyR"), {}), "reload");
  assert.equal(menuKeyAction(russian("и", "KeyB"), {}), "toggle-sidebar");
  assert.equal(menuKeyAction(russian("х", "BracketLeft"), {}), "back");
  assert.equal(menuKeyAction(russian("а", "KeyF", {}), {}), null);
  assert.equal(menuKeyAction(russian("а", "KeyF"), { playerMute: "ctrl+f" }), null);
  assert.equal(menuKeyAction(russian("а", "KeyF"), { playerMute: "ctrl+а" }), null);
});

test("no menu key is a shortcut's default, and one given to something else is left to it", () => {
  for (const { bindings, action } of MENU_KEYS) {
    for (const binding of bindings) {
      const key = binding.split("+").pop()!;
      const event = press(key, {
        ctrlKey: binding.startsWith("ctrl+"),
        altKey: binding.startsWith("alt+"),
      });
      assert.equal(menuKeyAction(event, {}), action, binding);
    }
  }
  assert.equal(menuKeyAction(ctrl("r"), { playerReloadSource: "ctrl+r" }), null);
});

test("a key with the Windows key is written as such", () => {
  assert.equal(formatBindingForDisplay("meta+k"), "Win + K");
});
