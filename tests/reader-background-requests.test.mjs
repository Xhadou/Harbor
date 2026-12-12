import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

function load(path, mocks) {
  const { outputText } = ts.transpileModule(
    readFileSync(new URL(`../${path}`, import.meta.url), "utf8"),
    {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
    },
  );
  const module = { exports: {} };
  new Function("require", "module", "exports", outputText)(
    (name) => {
      assert.ok(Object.hasOwn(mocks, name), `Unexpected dependency: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
  );
  return module.exports;
}

test("background plugin lookups cannot use the interactive text transport", async () => {
  const calls = [];
  const response = () => new Response("catalog", { headers: { "content-type": "text/html" } });
  const { runPluginHttp } = load("src/lib/manga/plugins/host-http.ts", {
    "@/lib/safe-fetch": {
      FINAL_URL_HEADER: "x-harbor-final-url",
      safeFetch: async (...args) => {
        calls.push(["interactive", ...args]);
        return response();
      },
      safeFetchBytes: async (...args) => {
        calls.push(["quiet", ...args]);
        return response();
      },
    },
    "@/lib/privacy/blocklist": { isBlockedUrl: () => false },
    "@/lib/subtitles/provider-url": { SUBTITLE_PUBLIC_NETWORK_HEADER: "x-test-public" },
    "@/lib/same-site-host": { sameSiteHost: (a, b) => a === b },
  });
  const result = await runPluginHttp("https://source.example/catalog", {}, { background: true });
  assert.equal(result.body, "catalog");
  assert.equal(calls[0][0], "quiet");
  assert.equal(calls[0][3], 20_000);
  assert.equal(calls[0][4], 8 * 1024 * 1024);
  await runPluginHttp("https://source.example/chapter", {});
  assert.equal(calls[1][0], "interactive");
});

function effectFor(path, marker, globals) {
  const source = ts.createSourceFile(
    path,
    readFileSync(new URL(`../${path}`, import.meta.url), "utf8"),
    ts.ScriptTarget.Latest,
    true,
    ts.ScriptKind.TSX,
  );
  let callback;
  function visit(node) {
    if (
      ts.isCallExpression(node) &&
      node.expression.getText(source) === "useEffect" &&
      node.arguments[0]?.getText(source).includes(marker)
    )
      callback = node.arguments[0].getText(source);
    ts.forEachChild(node, visit);
  }
  visit(source);
  assert.ok(callback, `Missing effect: ${marker}`);
  const { outputText } = ts.transpileModule(`const effect = ${callback};`, {
    compilerOptions: { target: ts.ScriptTarget.ES2022 },
  });
  return new Function(...Object.keys(globals), `${outputText}\nreturn effect;`)(
    ...Object.values(globals),
  );
}

test("ebook catalog subscriptions only run while browsing and invalidate late results on exit", () => {
  let requests = 0;
  let subscriptions = 0;
  let unsubscribed = 0;
  const subscribe = () => {
    subscriptions++;
    return () => {
      unsubscribed++;
    };
  };
  const globals = {
    browsing: false,
    loadSources: () => {
      requests++;
    },
    subscribeEBookSources: subscribe,
    subscribeEBookExtensions: subscribe,
    sourceSeq: { current: 1 },
    searchTimer: { current: undefined },
    window: { clearTimeout() {} },
  };
  effectFor("src/views/ebook.tsx", "subscribeEBookSources(loadSources)", globals)();
  assert.equal(requests, 0);
  assert.equal(subscriptions, 0);
  const cleanup = effectFor("src/views/ebook.tsx", "subscribeEBookSources(loadSources)", {
    ...globals,
    browsing: true,
  })();
  assert.equal(requests, 1);
  assert.equal(subscriptions, 2);
  cleanup();
  assert.equal(globals.sourceSeq.current, 2);
  assert.equal(unsubscribed, 2);
});

test("background ebook searches keep a separate worker from user-selected source requests", async () => {
  const path = "src/lib/ebook/providers.ts";
  const source = ts.createSourceFile(
    path,
    readFileSync(new URL(`../${path}`, import.meta.url), "utf8"),
    ts.ScriptTarget.Latest,
    true,
  );
  const mocks = Object.fromEntries(
    source.statements
      .filter(ts.isImportDeclaration)
      .map((entry) => [entry.moduleSpecifier.text, {}]),
  );
  const workers = [];
  mocks["./extensions"] = {
    subscribeEBookExtensions() {},
    loadEBookExtensions: async () => {},
    installedEBookPlugins: () => [{ id: "one", name: "One", enabled: true }],
  };
  mocks["./sources"] = { listEBookSources: () => [] };
  mocks["./api"] = { dedupeEBooks: (items) => items, mergeEBookMetadata: (items) => items };
  mocks["@/lib/manga/plugins/worker-host"] = {
    PluginWorker: class {
      constructor(_plugin, options) {
        this.background = options.httpPolicy.background;
        this.calls = 0;
        workers.push(this);
      }
      async call() {
        this.calls++;
        return [];
      }
    },
  };
  const api = load(path, mocks);
  await api.searchSourceEBookCatalog("Title", "all", { background: true });
  await api.searchSourceEBookCatalog("Title", "plugin:one");
  await api.searchSourceEBookCatalog("Another", "all", { background: true });
  assert.equal(workers.length, 2);
  assert.deepEqual(
    workers.map((worker) => [worker.background, worker.calls]),
    [
      [true, 2],
      [false, 1],
    ],
  );
});
