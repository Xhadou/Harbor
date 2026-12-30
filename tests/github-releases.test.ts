// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import ts from "typescript";

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

function load(path: string, mocks: Record<string, unknown>) {
  const module = { exports: {} };
  const output = ts.transpileModule(read(path), {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  }).outputText;
  new Function("require", "module", "exports", output)(
    (name: string) => {
      assert.ok(Object.hasOwn(mocks, name), name);
      return mocks[name];
    },
    module,
    module.exports,
  );
  return module.exports;
}

/** GitHub's list as it answers: only as many as were asked for, 30 without a number. */
function harness(all: unknown[]) {
  const asked: URL[] = [];
  const safeFetch = async (address: string) => {
    const url = new URL(address);
    asked.push(url);
    const count = Math.min(Number(url.searchParams.get("per_page") ?? 30), 100);
    return new Response(JSON.stringify(all.slice(0, count)), { status: 200 });
  };
  const api = load("src/lib/updater/github-releases.ts", {
    "@/lib/safe-fetch": { safeFetch },
    "@/lib/platform": { isWindowsDesktop: () => false },
    "./github-release-format": load("src/lib/updater/github-release-format.ts", {}),
  }) as typeof import("../src/lib/updater/github-releases");
  return { api, asked };
}

const others = Array.from({ length: 98 }, (_, i) => ({
  tag_name: `${["android", "tv", "ios"][i % 3]}-v1.0.${i}`,
  body: "- another app's",
  assets: [],
}));

test("the Mac's releases are found under 98 of Harbor's other apps", async () => {
  const { api, asked } = harness([
    ...others,
    { tag_name: "v1.1.2", body: "- newest", published_at: "2026-12-30T00:00:00Z" },
    { tag_name: "v1.1.1", body: "- before", published_at: "2026-12-29T00:00:00Z" },
  ]);
  const history = await api.githubVersionHistory();
  assert.deepEqual(
    history.map((entry) => entry.version),
    ["1.1.2", "1.1.1"],
  );
  assert.deepEqual((await api.githubReleaseNote("1.1.1"))?.intro, "before");
  assert.equal(asked.length, 1);
  assert.equal(asked[0].searchParams.get("per_page"), "100");
});
