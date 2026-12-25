import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import test from "node:test";
import ts from "typescript";

// Sessions follow the account, not the profile: a connection made once serves every
// profile on the device, and losing one to a debounce window costs a manual re-login
// (a rotated refresh token is invalid server-side as soon as it is issued).
const file = fileURLToPath(new URL("../src/lib/secret-store.ts", import.meta.url));
const ROSTER = JSON.stringify({
  activeId: "p_second",
  profiles: [{ id: "p_main", isPrimary: true }, { id: "p_second" }],
});

function harness({
  store: initial = {},
  roster = ROSTER,
  shared = null,
  fails = { read: "" },
} = {}) {
  const writes = [];
  const timers = [];
  // Two harnesses given the same `shared` object are two windows over one saved store.
  const state = shared ?? { ...initial };
  const mocks = {
    "@tauri-apps/api/core": {
      invoke: async (command, args) => {
        if (command === "secrets_read") {
          // A command's error reaches the page as the bare text.
          if (fails.read) throw fails.read;
          return JSON.stringify(state);
        }
        if (command === "secrets_write") {
          const parsed = JSON.parse(args.content);
          writes.push(parsed);
          for (const key of Object.keys(state)) delete state[key];
          Object.assign(state, parsed);
        }
        return null;
      },
    },
  };
  const originalWindow = globalThis.window;
  const originalStorage = globalThis.localStorage;
  globalThis.window = {
    setTimeout: (fn, ms) => {
      timers.push({ fn, ms });
      return timers.length;
    },
    clearTimeout: () => {},
    addEventListener: () => {},
    removeEventListener: () => {},
    dispatchEvent: () => true,
  };
  globalThis.localStorage = {
    length: 0,
    key: () => null,
    getItem: (key) => (key === "harbor.profiles.v1" ? roster : null),
    setItem: () => {},
    removeItem: () => {},
  };

  const compiled = ts.transpileModule(readFileSync(file, "utf8"), {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  }).outputText;
  const module = { exports: {} };
  const require = (name) => {
    if (mocks[name]) return mocks[name];
    throw new Error(`Unexpected import: ${name}`);
  };
  new Function("require", "module", "exports", compiled)(require, module, module.exports);
  return {
    api: module.exports,
    writes,
    timers,
    state,
    restore: () => {
      globalThis.window = originalWindow;
      globalThis.localStorage = originalStorage;
    },
  };
}

test("session keys persist immediately instead of waiting for the debounce", async () => {
  const h = harness();
  try {
    await h.api.loadSecrets();
    h.api.setSecret("harbor.trakt.session.v1", JSON.stringify({ refreshToken: "r" }));
    await h.api.flushSecrets();
    assert.equal(h.timers.length, 0, "a session write must not wait for a timer");
    assert.ok(h.writes.length >= 1, "the session write landed without a timer");
    assert.deepEqual(h.writes[0], { "harbor.trakt.session.v1": '{"refreshToken":"r"}' });
    h.api.setSecret("harbor.simkl.session.v1", JSON.stringify({ accessToken: "a" }));
    await h.api.flushSecrets();
    assert.deepEqual(h.writes[h.writes.length - 1], {
      "harbor.trakt.session.v1": '{"refreshToken":"r"}',
      "harbor.simkl.session.v1": '{"accessToken":"a"}',
    });
    h.api.setSecret("harbor.trakt.session.v1", null);
    await h.api.flushSecrets();
    assert.deepEqual(h.writes[h.writes.length - 1], {
      "harbor.simkl.session.v1": '{"accessToken":"a"}',
    });
  } finally {
    h.restore();
  }
});

test("keys outside the session set still batch behind the debounce", async () => {
  const h = harness();
  try {
    await h.api.loadSecrets();
    h.api.setSecret("harbor.theme.choice", "dark");
    await Promise.resolve();
    assert.equal(h.writes.length, 0, "a plain key waits for the debounce");
    assert.equal(h.timers.length, 1);
    h.timers[0].fn();
    await h.api.flushSecrets();
    assert.ok(h.writes.length >= 1);
    assert.deepEqual(h.writes[h.writes.length - 1], { "harbor.theme.choice": "dark" });
  } finally {
    h.restore();
  }
});

test("a window's write keeps what another window saved since it loaded", async () => {
  const saved = {};
  const a = harness({ shared: saved });
  const b = harness({ shared: saved });
  try {
    await a.api.loadSecrets();
    await b.api.loadSecrets();
    b.api.setSecret("harbor.trakt.session.v1", "from-b");
    await b.api.flushSecrets();
    // Window A loaded before B signed in; its own write must not take B's sign-in away.
    a.api.setSecret("harbor.simkl.session.v1", "from-a");
    await a.api.flushSecrets();
    assert.deepEqual(saved, {
      "harbor.trakt.session.v1": "from-b",
      "harbor.simkl.session.v1": "from-a",
    });
    assert.equal(a.api.getSecret("harbor.trakt.session.v1"), "from-b");
  } finally {
    a.restore();
    b.restore();
  }
});

test("sign-ins kept in browser storage by older builds count as secrets; their markers do not", () => {
  const h = harness();
  try {
    for (const key of [
      "harbor.auth.default",
      "harbor.auth",
      "harbor.nuvio.state.v1",
      "harbor.theme-session.p_main",
      "harbor.iptv.playlists.v1",
      "harbor.settings-secrets.v1.shared",
    ]) {
      assert.equal(h.api.isSecretKey(key), true, key);
    }
    for (const key of [
      "harbor.auth.migrated.v1",
      "harbor.theme-session.repaired.v2",
      "harbor.settings",
      "harbor.authority",
    ]) {
      assert.equal(h.api.isSecretKey(key), false, key);
    }
  } finally {
    h.restore();
  }
});

test("a store that can't be read just now is not written over", async () => {
  const saved = { "harbor.trakt.session.v1": "old" };
  const fails = { read: "" };
  const h = harness({ shared: saved, fails });
  try {
    await h.api.loadSecrets();
    fails.read = "not now: decrypting sign-ins failed";
    // Another window's, which this one has not seen.
    saved["harbor.trakt.session.v1"] = "newer";
    h.api.setSecret("harbor.simkl.session.v1", "mine");
    await h.api.flushSecrets();
    assert.equal(h.writes.length, 0);
    assert.equal(h.api.secretsSaved(), false);
    assert.equal(h.api.getSecret("harbor.simkl.session.v1"), "mine");
    fails.read = "";
    await h.api.flushSecrets();
    assert.deepEqual(saved, {
      "harbor.trakt.session.v1": "newer",
      "harbor.simkl.session.v1": "mine",
    });
    assert.equal(h.api.secretsSaved(), true);
  } finally {
    h.restore();
  }
});

test("any other failed read still leads to a write of all this window knows", async () => {
  const saved = { "harbor.trakt.session.v1": "old" };
  const fails = { read: "" };
  const h = harness({ shared: saved, fails });
  try {
    await h.api.loadSecrets();
    fails.read = "keychain read failed: denied";
    h.api.setSecret("harbor.simkl.session.v1", "mine");
    await h.api.flushSecrets();
    assert.deepEqual(saved, {
      "harbor.trakt.session.v1": "old",
      "harbor.simkl.session.v1": "mine",
    });
  } finally {
    h.restore();
  }
});
