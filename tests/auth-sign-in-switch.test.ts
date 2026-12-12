import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import { JSDOM } from "jsdom";
import * as React from "react";
import * as jsxRuntime from "react/jsx-runtime";
import { createRoot } from "react-dom/client";
import "./_localstorage-stub.ts";

type Profile = { id: string; shareStremioWith?: string };
type User = { _id: string; email: string };
type Auth = {
  user: User | null;
  authKey: string | null;
  signIn: (email: string, password: string) => Promise<void>;
};

// The same rule as `stremioSourceProfileId` in src/lib/profiles.tsx.
function stremioSourceProfileId(active: Profile | null, profiles: Profile[]): string | null {
  if (!active) return null;
  if (!active.shareStremioWith) return active.id;
  return profiles.some((p) => p.id === active.shareStremioWith)
    ? active.shareStremioWith
    : active.id;
}

const user = (id: string): User => ({ _id: id, email: `${id}@example.test` });
const saveLogin = (profile: string, id: string) =>
  localStorage.setItem(
    `harbor.auth.${profile}`,
    JSON.stringify({ authKey: `key-${id}`, user: user(id) }),
  );

/** The real AuthProvider on a real DOM; the profile list and the Stremio login call are stand-ins. */
async function mount(profiles: Profile[], activeId: string) {
  localStorage.clear();
  const dom = new JSDOM("<!doctype html><div id='app'></div>");
  const realWindow = (globalThis as { window?: unknown }).window;
  const realCustomEvent = globalThis.CustomEvent;
  Object.assign(globalThis, {
    window: dom.window,
    document: dom.window.document,
    CustomEvent: dom.window.CustomEvent,
    IS_REACT_ACT_ENVIRONMENT: true,
  });
  let active = activeId;
  let pendingLogin: (user: User) => void = () => {};
  const noop = () => {};
  const dependencies: Record<string, unknown> = {
    react: React,
    "react/jsx-runtime": jsxRuntime,
    "./profiles": {
      stremioSourceProfileId,
      useProfiles: () => ({
        profiles,
        activeProfile: profiles.find((p) => p.id === active) ?? null,
      }),
    },
    "./stremio": {
      getUser: async () => null,
      invalidateLibraryCache: noop,
      login: () =>
        new Promise((resolve) => {
          pendingLogin = (u) => resolve({ authKey: `key-${u._id}`, user: u });
        }),
    },
    "./watched-flag": { clearWatchedFlags: noop },
    "./movie-watched": { clearMovieWatched: noop },
    "./manual-watched": { clearManualWatched: noop },
    "./stremio-watched-sync": { clearStremioFreshWatched: noop },
    "./stremio-watched-pull": { resetReconciledStremioWatched: noop },
    "./local-cw": { clearAllLocalCw: noop },
    "./resume": { clearAllResumeForProfile: noop },
    "./continue-watching": { clearCwCache: noop },
    "./watchlist": { clearWatchlistCache: noop },
    "./active-profile-id": { isNuvioProviderActive: () => false },
  };
  const code = ts.transpileModule(
    readFileSync(new URL("../src/lib/auth.tsx", import.meta.url), "utf8"),
    {
      compilerOptions: {
        module: ts.ModuleKind.CommonJS,
        target: ts.ScriptTarget.ES2022,
        jsx: ts.JsxEmit.ReactJSX,
      },
    },
  ).outputText;
  const exports = {} as {
    AuthProvider: React.FC<{ children: React.ReactNode }>;
    useAuth: () => Auth;
  };
  new Function("require", "exports", code)((id: string) => {
    assert.ok(id in dependencies, `unexpected import ${id}`);
    return dependencies[id];
  }, exports);
  let latest!: Auth;
  const Fixture = () => {
    latest = exports.useAuth();
    return null;
  };
  const root = createRoot(dom.window.document.querySelector("#app")!);
  const render = () =>
    React.act(async () =>
      root.render(React.createElement(exports.AuthProvider, null, React.createElement(Fixture))),
    );
  await render();
  return {
    auth: () => latest,
    switchTo: async (id: string) => {
      active = id;
      await render();
    },
    finishLogin: (u: User) => React.act(async () => pendingLogin(u)),
    done: () => {
      Object.assign(globalThis, { window: realWindow, CustomEvent: realCustomEvent });
    },
  };
}

test("a sign-in that finishes after a switch to a profile with its own login does not replace that login", async () => {
  const h = await mount([{ id: "p1" }, { id: "p2" }], "p1");
  try {
    saveLogin("p2", "second");
    const started = h.auth().signIn("a@example.test", "pw");
    await h.switchTo("p2");
    assert.equal(h.auth().user?._id, "second");
    await h.finishLogin(user("first"));
    await started;
    assert.equal(h.auth().user?._id, "second", "the profile on screen keeps its own login");
    assert.equal(
      JSON.parse(localStorage.getItem("harbor.auth.p1")!).user._id,
      "first",
      "the login is still stored for the profile it started under",
    );
  } finally {
    h.done();
  }
});

test("a sign-in that finishes on the profile it started under sets the session", async () => {
  const h = await mount([{ id: "p1" }], "p1");
  try {
    const started = h.auth().signIn("a@example.test", "pw");
    await h.finishLogin(user("first"));
    await started;
    assert.equal(h.auth().user?._id, "first");
  } finally {
    h.done();
  }
});

test("a sign-in started under a profile on a shared login still sets the session of the profile that owns it", async () => {
  const h = await mount([{ id: "p1" }, { id: "p2", shareStremioWith: "p1" }], "p2");
  try {
    saveLogin("p1", "old");
    localStorage.setItem("harbor.moviewatched.v1.p1", '["tt1"]');
    localStorage.setItem("harbor.moviewatched.v1", '["tt9"]');
    const started = h.auth().signIn("a@example.test", "pw");
    await h.switchTo("p1");
    await h.finishLogin(user("shared"));
    await started;
    assert.equal(h.auth().user?._id, "shared", "p1 is on screen and reads that login");
    assert.equal(localStorage.getItem("harbor.moviewatched.v1.p1"), null);
    assert.equal(
      localStorage.getItem("harbor.moviewatched.v1"),
      null,
      "p1 is on screen and its caches belong to the old account",
    );
  } finally {
    h.done();
  }
});

test("a switch mid-sign-in leaves the global caches of the profile now on screen alone", async () => {
  const h = await mount([{ id: "p1" }, { id: "p2" }], "p1");
  try {
    saveLogin("p1", "old");
    saveLogin("p2", "second");
    localStorage.setItem("harbor.moviewatched.v1.p1", '["tt1"]');
    localStorage.setItem("harbor.moviewatched.v1", '["tt9"]');
    const started = h.auth().signIn("a@example.test", "pw");
    await h.switchTo("p2");
    await h.finishLogin(user("new"));
    await started;
    assert.equal(localStorage.getItem("harbor.moviewatched.v1.p1"), null);
    assert.equal(localStorage.getItem("harbor.moviewatched.v1"), '["tt9"]');
  } finally {
    h.done();
  }
});

test("a different account signing in on the profile on screen clears its global caches too", async () => {
  const h = await mount([{ id: "p1" }], "p1");
  try {
    saveLogin("p1", "old");
    localStorage.setItem("harbor.moviewatched.v1.p1", '["tt1"]');
    localStorage.setItem("harbor.moviewatched.v1", '["tt9"]');
    const started = h.auth().signIn("a@example.test", "pw");
    await h.finishLogin(user("new"));
    await started;
    assert.equal(localStorage.getItem("harbor.moviewatched.v1.p1"), null);
    assert.equal(localStorage.getItem("harbor.moviewatched.v1"), null);
  } finally {
    h.done();
  }
});
