import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import test from "node:test";

const read = (path) =>
  readFileSync(new URL(`../src/views/settings/${path}`, import.meta.url), "utf8");

const paths = JSON.parse(
  readFileSync(new URL("../src/assets/loaf-icons.json", import.meta.url), "utf8"),
);

function marks(group) {
  const source = read("set-icon.tsx")
    .split("const " + group + ":")[1]
    .split("};")[0];
  const entries = [...source.matchAll(/^\s*"?(\w+)"?: "(\w+)"/gm)];
  for (const [, name, key] of entries) assert.ok(paths[key], name + " needs " + key);
  return new Set(entries.map(([, name]) => name));
}

test("every settings section and nested tab has a Loaf mark or its own logo", () => {
  const destinations = marks("destinations");
  const sections = [...read("section-icons.ts").matchAll(/: "(\w+)"/g)];
  const tabs = [...read("tab-registry.ts").matchAll(/icon: "(\w+)"/g)];
  assert.ok(sections.length && tabs.length);
  for (const [, name] of [...sections, ...tabs]) {
    if (name !== "Loaf") assert.ok(destinations.has(name), name);
  }
});

// A name outside these sources would be drawn as a circle.
test("every settings icon has a drawing or a named fallback", () => {
  const files = new Set(
    readdirSync(new URL("../src/assets/settings-icons/", import.meta.url))
      .filter((file) => file.endsWith(".svg"))
      .map((file) => file.slice(0, -4)),
  );
  const mapped = new Map(
    [...read("settings-icon-map.ts").matchAll(/^\s*"?(\w+)"?\s*:\s*"([^"]+)"/gm)].map((m) => [
      m[1],
      m[2],
    ]),
  );
  const fallback = read("set-icon.tsx").match(/const FALLBACK[^=]*=\s*\{([^}]*)\}/);
  assert.ok(fallback, "set-icon.tsx names its fallback icons");
  const named = new Set(
    fallback[1]
      .split(",")
      .map((name) => name.trim())
      .filter(Boolean),
  );

  const used = [
    ...[...read("icons.ts").matchAll(/setIconComponent\("(\w+)"\)/g)].map((m) => m[1]),
    ...[...read("section-icons.ts").matchAll(/:\s*"(\w+)"/g)].map((m) => m[1]),
  ];
  assert.ok(used.length > 200);
  const shared = new Set([...marks("actions"), ...marks("destinations")]);
  const undrawn = used.filter(
    (name) => !shared.has(name) && !files.has(mapped.get(name) ?? "") && !named.has(name),
  );
  assert.deepEqual(undrawn, []);
});
