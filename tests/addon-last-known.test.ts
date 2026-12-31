import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import type { Addon } from "../src/lib/addons.ts";

const code = ts.transpileModule(readFileSync("src/lib/addons.ts", "utf8"), {
  compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
}).outputText;

/** The account calls of addons.ts over a server whose reads are answered by hand. */
function server() {
  const reads: Array<(addons: Addon[] | null) => void> = [];
  const safeFetch = (url: string) => {
    if (url.endsWith("addonCollectionSet"))
      return Promise.resolve(Response.json({ result: { success: true } }));
    return new Promise<Response>((resolve) =>
      reads.push((addons) =>
        resolve(addons ? Response.json({ result: { addons } }) : new Response("", { status: 500 })),
      ),
    );
  };
  const api = {} as typeof import("../src/lib/addons.ts");
  new Function("require", "exports", code)(
    (name: string) => (name === "@/lib/safe-fetch" ? { safeFetch } : {}),
    api,
  );
  return { api, reads };
}

const addon = (name: string): Addon => ({
  transportUrl: `https://${name}.example/manifest.json`,
  manifest: { id: name, name },
});
const names = (api: typeof import("../src/lib/addons.ts"), key: string) =>
  api.lastKnownUserAddons(key)?.map((a) => a.manifest.id);

test("each login keeps its own last list, and a failed read does not empty it", async () => {
  const { api, reads } = server();
  assert.equal(api.lastKnownUserAddons("one"), null);
  const first = api.userAddons("one");
  reads[0]([addon("a"), addon("b")]);
  await first;
  assert.deepEqual(names(api, "one"), ["a", "b"]);
  assert.equal(api.lastKnownUserAddons("two"), null);
  const second = api.userAddons("one");
  reads[1](null);
  assert.deepEqual(await second, []);
  assert.deepEqual(names(api, "one"), ["a", "b"]);
});

test("a removed add-on leaves the list at once, and an earlier read cannot bring it back", async () => {
  const { api, reads } = server();
  const stale = api.userAddons("one");
  await api.setUserAddons("one", [addon("a")]);
  reads[0]([addon("a"), addon("b")]);
  await stale;
  assert.deepEqual(names(api, "one"), ["a"]);
  api.dropLastKnownAddons((a) => a.manifest.id === "a");
  assert.deepEqual(names(api, "one"), []);
});
