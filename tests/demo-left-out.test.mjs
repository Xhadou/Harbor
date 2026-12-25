import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { build, loadConfigFromFile } from "vite";

const ROOT = fileURLToPath(new URL("..", import.meta.url));
// In the page's title, its storage and its refusals, so in any piece of the demo.
const MARKER = /harbor-demo|harborDemo|demo\.invalid|src\/lib\/demo/i;

/** The project's own configuration, as a build with `demo` switched on or off reads it. */
async function configOf(demo) {
  const before = process.env.VITE_HARBOR_DEMO;
  if (demo) process.env.VITE_HARBOR_DEMO = "1";
  else delete process.env.VITE_HARBOR_DEMO;
  try {
    const env = { command: "build", mode: "production" };
    const { config } = await loadConfigFromFile(env, "vite.config.ts", ROOT, "silent");
    return { ...config, plugins: config.plugins.flat(Infinity).filter(Boolean) };
  } finally {
    if (before === undefined) delete process.env.VITE_HARBOR_DEMO;
    else process.env.VITE_HARBOR_DEMO = before;
  }
}

// Styles and pictures take most of a build's time and can hold no code.
const scriptsOnly = {
  name: "scripts-only",
  enforce: "pre",
  load: (id) =>
    /\.(css|svg|png|jpe?g|webp|gif|avif|mp3|wav|ogg|mp4|webm|woff2?|onnx|tflite)(\?|$)/.test(id)
      ? "export default ''"
      : null,
};

test("a normal build has nothing of the demo in it", async () => {
  const outDir = mkdtempSync(join(tmpdir(), "harbor-left-out-"));
  try {
    const config = await configOf(false);
    const plugins = config.plugins.filter(({ name }) => !/tailwind|mac-edition-diet/.test(name));
    const { output } = await build({
      ...config,
      root: ROOT,
      configFile: false,
      logLevel: "silent",
      plugins: [scriptsOnly, ...plugins],
      publicDir: false,
      build: {
        ...config.build,
        outDir,
        write: false,
        minify: false,
        reportCompressedSize: false,
        rollupOptions: {
          ...config.build.rollupOptions,
          // Kept even where nothing uses it, so that a mere import would show.
          treeshake: false,
          // Packages can't import the demo.
          external: (id, importer) => !!importer && /^(?!@\/)[@\w]/.test(id),
        },
      },
    });
    const pages = output.filter(({ fileName }) => fileName.endsWith(".html"));
    const scripts = output.filter(({ type }) => type === "chunk");
    assert.equal(pages.length, 1);
    assert.ok(scripts.length > 50, `only ${scripts.length} scripts were built`);
    for (const file of [...pages, ...scripts]) {
      assert.doesNotMatch(String(file.code ?? file.source), MARKER, file.fileName);
      for (const id of file.moduleIds ?? []) assert.doesNotMatch(id, MARKER, file.fileName);
    }
  } finally {
    rmSync(outDir, { recursive: true, force: true });
  }
});

test("the demo build has it, in front of everything else", async () => {
  const { plugins } = await configOf(true);
  const demo = plugins.find(({ name }) => name === "harbor-demo");
  const { html, tags } = await demo.transformIndexHtml.handler(
    '<link rel="preconnect" href="https://example.com" />\n<title>Harbor</title>',
  );
  assert.equal(html, "<title>Harbor</title>");
  assert.deepEqual(
    tags.map(({ tag, injectTo }) => [tag, injectTo]),
    [
      ["meta", "head-prepend"],
      ["script", "head-prepend"],
    ],
  );
  assert.match(tags[1].children, MARKER);
  assert.doesNotMatch(tags[0].attrs.content, /https:|\*/);
});
