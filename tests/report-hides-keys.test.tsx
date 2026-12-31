// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test, { afterEach } from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";
import { createRoot } from "react-dom/client";

const dom = new JSDOM("<html><body><div id='root'></div></body></html>", {
  url: "http://tauri.localhost/",
  pretendToBeVisual: true,
});
Object.assign(globalThis, {
  window: dom.window,
  document: dom.window.document,
  location: dom.window.location,
  localStorage: dom.window.localStorage,
  CustomEvent: dom.window.CustomEvent,
  HTMLElement: dom.window.HTMLElement,
  IS_REACT_ACT_ENVIRONMENT: true,
  __APP_VERSION__: "test",
});
dom.window.matchMedia = (() => ({ matches: true, addEventListener() {} })) as never;

const sent: string[] = [];
globalThis.fetch = (async (_url: string, init: { body: FormData }) => {
  sent.push(JSON.stringify([...init.body.entries()]));
  return new Response('{"id":"HB-1"}');
}) as never;

const { ErrorView, showHarborError } = await import("../src/components/error-view.tsx");
const { collectDiagnostics, installBugReportErrorCapture, submitBugReport } =
  await import("../src/lib/bug-report.ts");

const KEY = "abcd1234secret";
/** What src-tauri/src/http_fetch.rs answers when a request cannot be sent. */
const NATIVE = `send: error sending request for url (https://api.themoviedb.org/3/movie/1?api_key=${KEY})`;
const FRAME = "http://tauri.localhost/assets/index-Ab12.js:12:345";

const uncaught = (reason: unknown) =>
  React.act(async () => {
    const event = new dom.window.Event("unhandledrejection");
    window.dispatchEvent(Object.assign(event, { reason }));
  });
const page = () => document.body.textContent ?? "";
const sendErrorReport = async () => {
  const button = [...document.querySelectorAll("button")].find(
    (b) => b.textContent === "Submit report",
  );
  assert.ok(button, "the error page is shown");
  await React.act(async () => button.click());
  assert.equal(sent.length, 1);
  return sent[0];
};
const sendBugReport = async () => {
  const diagnostics = await collectDiagnostics({
    playerEngine: "mpv",
    region: "IN",
    hasTmdb: true,
    hasRpdb: false,
    hasTrakt: false,
    hasStremio: false,
    debridCount: 0,
    addonCount: 0,
    iptvCount: 0,
  });
  await submitBugReport(
    {
      summary: "Nothing loads",
      severity: "normal",
      steps: "",
      expected: "",
      actual: "",
      reporterName: "",
      reporterGithub: "",
      reporterContact: "",
      consentCredit: false,
    },
    diagnostics,
  );
  assert.equal(sent.length, 1);
  return sent[0];
};

installBugReportErrorCapture();
const root = createRoot(document.getElementById("root")!);
await React.act(async () => root.render(<ErrorView />));

afterEach(async () => {
  sent.length = 0;
  await React.act(async () => root.render(null));
  await React.act(async () => root.render(<ErrorView />));
});

test("an uncaught native fetch error reaches the error report without its key", async () => {
  await uncaught(NATIVE);
  const report = await sendErrorReport();
  assert.ok(!report.includes(KEY), report);
  assert.match(report, /error sending request for url \(api\.themoviedb\.org\/3\/…/);
});

test("the error page neither shows nor copies the key", async () => {
  await uncaught(new Error(NATIVE));
  assert.match(page(), /error sending request/);
  assert.ok(!page().includes(KEY), page());
});

test("a crash shown by the app itself is sent without its key", async () => {
  await React.act(async () =>
    showHarborError({ code: "Crash", title: NATIVE, message: NATIVE, detail: NATIVE }),
  );
  assert.ok(!page().includes(KEY), page());
  const report = await sendErrorReport();
  assert.ok(!report.includes(KEY), report);
});

test("the bug report's recent errors hold no key", async () => {
  await uncaught(NATIVE);
  await React.act(async () => {
    window.dispatchEvent(new dom.window.ErrorEvent("error", { message: `Uncaught ${NATIVE}` }));
  });
  const report = await sendBugReport();
  assert.ok(!report.includes(KEY), report);
  assert.match(report, /error sending request for url \(api\.themoviedb\.org\/3\/…/);
});

test("a report still says where in the app's own code it went wrong", async () => {
  const error = new Error("x is undefined");
  error.stack = `Error: x is undefined\n    at play (${FRAME})\n    at ${FRAME}`;
  await uncaught(error);
  const report = await sendErrorReport();
  assert.equal(report.split(FRAME).length - 1, 2, report);
});
