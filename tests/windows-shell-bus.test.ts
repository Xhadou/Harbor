import assert from "node:assert/strict";
import { beforeEach, test } from "node:test";
import { JSDOM } from "jsdom";

const dom = new JSDOM("<html dir='ltr'><body></body></html>");
Object.assign(globalThis, {
  window: dom.window,
  document: dom.window.document,
  CustomEvent: dom.window.CustomEvent,
});

const { shellBus } = await import("../src/chrome/windows/shell-bus.ts");
const { hasNativeShell, onNativeEvent, pushNativeState } =
  await import("../src/chrome/mac/native-events.ts");
const { layoutReport, nextPane, startShellPane } =
  await import("../src/chrome/windows/shell-pane.ts");

const settle = () => new Promise((done) => setTimeout(done, 0));
const heard: unknown[] = [];
beforeEach(() => heard.splice(0));

test("there is no native shell outside the Mac app, so state goes to the page's own", () => {
  assert.equal(hasNativeShell(), false);
  pushNativeState("mac_native_toolbar_set", {
    visible: true,
    canGoBack: false,
    searchVisible: true,
  });
  // Nobody was listening when it was said; the first read has it all the same.
  assert.deepEqual(shellBus.read("mac_native_toolbar_set"), {
    visible: true,
    canGoBack: false,
    searchVisible: true,
  });
});

test("only the last state of each kind is kept, and a listener hears each one", () => {
  const stop = shellBus.subscribe((command, payload) => heard.push([command, payload]));
  shellBus.push("mac_native_dock_set", '{"recent":[1]}');
  shellBus.push("mac_native_dock_set", '{"recent":[2]}');
  stop();
  shellBus.push("mac_native_dock_set", '{"recent":[3]}');
  assert.deepEqual(heard, [
    ["mac_native_dock_set", { recent: [1] }],
    ["mac_native_dock_set", { recent: [2] }],
  ]);
  assert.deepEqual(shellBus.read("mac_native_dock_set"), { recent: [3] });
});

test("the search field's text is still known after a request that only moves its focus", () => {
  shellBus.push("mac_native_search_set", '{"text":"harbour"}');
  shellBus.push("mac_native_search_set", '{"focused":true}');
  assert.deepEqual(shellBus.read("mac_native_search_set"), { text: "harbour", focused: true });
});

test("what is pressed in the shell reaches the page as the native event does", async () => {
  const stop = onNativeEvent("sidebar-select", (payload) => heard.push(payload));
  await settle();
  shellBus.report("sidebar-select", { id: "home" });
  stop();
  shellBus.report("sidebar-select", { id: "movies" });
  assert.deepEqual(heard, [{ id: "home" }]);
});

test("the layout report has the Mac's measures", () => {
  assert.deepEqual(layoutReport(true, 340, false), {
    titlebarInset: 52,
    sidebarWidth: 240,
    sidebarVisible: true,
    controlsInset: 16,
    sidebarMotionMs: 340,
  });
  assert.equal(layoutReport(false, 0, false).sidebarWidth, 0);
  assert.equal(layoutReport(false, 0, false).sidebarVisible, false);
});

test("the pane slides when the person moves it, or the page asks, and not otherwise", () => {
  const on = { visible: true, collapsed: false };
  const first = nextPane(null, on, false);
  assert.deepEqual(first, { wanted: true, shown: true, slides: false });
  assert.equal(nextPane(first, { ...on, slide: true }, false), first);
  assert.equal(nextPane(first, { visible: true, collapsed: true }, false).slides, true);
  assert.equal(nextPane(first, { visible: false, collapsed: false }, false).slides, false);
  assert.equal(
    nextPane(first, { visible: false, collapsed: false, slide: true }, false).slides,
    true,
  );
  assert.equal(nextPane(first, { visible: true, collapsed: true }, true).slides, false);
});

test("a page that asked before the shell was there still gets its sidebar and insets", async () => {
  shellBus.push("mac_native_sidebar_set", '{"visible":true,"collapsed":false}');
  const stopListening = onNativeEvent("layout", (layout) => heard.push(layout));
  await settle();
  const stopPane = startShellPane();
  await settle();
  assert.deepEqual(heard, [layoutReport(true, 0, false)]);
  // The person hides it, and a request for the state is answered at once.
  shellBus.push("mac_native_sidebar_set", '{"visible":true,"collapsed":true}');
  await settle();
  assert.deepEqual(heard[1], layoutReport(false, 340, false));
  shellBus.push(
    "mac_native_toolbar_set",
    '{"visible":true,"canGoBack":false,"searchVisible":true}',
  );
  assert.deepEqual(heard[2], layoutReport(false, 0, false));
  stopPane();
  stopListening();
});
