import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

class PluginError extends Error {
  constructor(code) {
    super(code);
    this.code = code;
  }
}

function repos(hasAndroidExtensions, format) {
  const source = readFileSync(
    new URL("../src/lib/streams/plugins/repos.ts", import.meta.url),
    "utf8",
  );
  const compiled = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const module = { exports: {} };
  const stubs = {
    "@/lib/features/edition": { HAS_ANDROID_EXTENSIONS: hasAndroidExtensions },
    "@/lib/safe-fetch": { safeFetch: async () => new Response("{}") },
    "@/lib/manga/plugins/host-http": { assertSafeUrl: (url) => url },
    "./manifest": {
      parseStreamRepoManifest: () => ({ name: "Test", format, entries: [] }),
    },
    "./types": { PluginError },
  };
  new Function("require", "module", "exports", compiled)(
    (id) => stubs[id] ?? {},
    module,
    module.exports,
  );
  return module.exports;
}

const URL_ = "https://example.test/repo.json";

test("an edition without Android extensions refuses their repositories only", async () => {
  await assert.rejects(repos(false, "android-extension").fetchStreamRepoManifest(URL_), {
    code: "android-extensions",
  });
  for (const format of ["harbor", "provider-script"]) {
    assert.equal((await repos(false, format).fetchStreamRepoManifest(URL_)).format, format);
  }
});

test("an edition with them still reads an Android extension repository", async () => {
  const repo = await repos(true, "android-extension").fetchStreamRepoManifest(URL_);
  assert.equal(repo.format, "android-extension");
});
