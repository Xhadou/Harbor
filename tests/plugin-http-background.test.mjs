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
