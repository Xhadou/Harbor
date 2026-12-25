import { readdirSync, readFileSync, rmSync } from "node:fs";
import { execSync } from "node:child_process";
import { build, defineConfig, type Plugin, type ViteDevServer, type HttpProxy } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";
import pkg from "./package.json" with { type: "json" };
import { desktopEdition } from "./scripts/tauri-args.mjs";

declare const process: { env: Record<string, string | undefined>; platform: string };

function silenceMediapipeSourcemap() {
  return {
    name: "silence-mediapipe-sourcemap",
    enforce: "pre" as const,
    load(id: string) {
      const file = id.split("?")[0];
      if (file.includes("@mediapipe") && file.endsWith(".mjs")) {
        const code = readFileSync(file, "utf-8").replace(/\/\/#\s*sourceMappingURL=[^\n]*/g, "");
        return { code, map: null };
      }
      return null;
    },
  };
}

function servePublicMediapipe() {
  return {
    name: "serve-public-mediapipe",
    apply: "serve" as const,
    configureServer(server: ViteDevServer) {
      server.middlewares.use((req, res, next) => {
        const path = (req.url ?? "").split("?")[0];
        if (!path.startsWith("/mp-wasm/") || path.includes("..") || !path.endsWith(".js")) {
          next();
          return;
        }
        let body: Buffer;
        try {
          body = readFileSync(`${server.config.root}/public${path}`);
        } catch {
          next();
          return;
        }
        res.setHeader("Content-Type", "text/javascript; charset=utf-8");
        res.setHeader("Cache-Control", "no-cache");
        res.end(body);
      });
    },
  };
}

// Files under public/ that only those sections load, plus four nothing loads at all
// (pdfjs/ is copied there by scripts/pdfjs-assets.mjs for a reader that is gone; ort/ is a
// second copy of what lib/face bundles itself; nosources.png and chest-open.png have no
// reference left). The no-SIMD MediaPipe build is for engines older than any these editions
// run on.
const PUBLIC_LEFT_OUT_OF_DESKTOP_EDITIONS = [
  "pdfjs",
  "ort",
  "nosources.png",
  "chest-open.png",
  "mp-wasm/vision_wasm_nosimd_internal.js",
  "mp-wasm/vision_wasm_nosimd_internal.wasm",
];

/**
 * Deletes every file in `dir` that nothing in the built output mentions. A file with a
 * hashed name that no script, stylesheet or page names cannot be asked for. It runs on the
 * finished output, not on the bundle in memory: the names of lazily loaded scripts and
 * stylesheets are only written into the scripts that load them at the very end, and a pass
 * made before that takes every such stylesheet for unused. Repeated until nothing more
 * goes, since a worker script that is no longer started is itself such a file, and is the
 * only thing naming the model it would have loaded.
 */
function removeUnmentionedFiles(outDir: string, dir: string): void {
  const readable = /\.(?:m?js|css|html|json)$/;
  const plainName = /^[\w.@~-]+$/;
  const everyFile = (folder: string): string[] =>
    readdirSync(folder, { withFileTypes: true }).flatMap((entry) =>
      entry.isDirectory() ? everyFile(`${folder}/${entry.name}`) : [`${folder}/${entry.name}`],
    );
  for (;;) {
    const texts = everyFile(outDir)
      .filter((file) => readable.test(file))
      .map((file) => readFileSync(file, "utf-8"));
    const mentioned = new Set<string>();
    for (const text of texts) {
      for (const name of text.match(/[\w.@~-]+\.\w+/g) ?? []) mentioned.add(name);
    }
    const unused = readdirSync(dir).filter((name) =>
      // A name with a character the pattern above cannot carry is looked for as it is.
      plainName.test(name) ? !mentioned.has(name) : !texts.some((text) => text.includes(name)),
    );
    if (unused.length === 0) return;
    for (const name of unused) rmSync(`${dir}/${name}`, { recursive: true, force: true });
  }
}

/**
 * Leaves out of the Mac and Windows editions what their missing sections would have used: the
 * files under public/ only they load, and the pictures and models their code imported. The
 * build writes an imported file to disk when it reads the import, before it knows whether the
 * code around it survives, so dropping the code alone leaves the files.
 */
function desktopEditionDiet(): Plugin {
  let outDir = "dist";
  let assetsDir = "assets";
  return {
    name: "harbor-desktop-edition-diet",
    apply: "build",
    enforce: "post",
    configResolved(config) {
      outDir = config.build.outDir;
      assetsDir = config.build.assetsDir;
    },
    closeBundle() {
      for (const path of PUBLIC_LEFT_OUT_OF_DESKTOP_EDITIONS) {
        rmSync(`${outDir}/${path}`, { recursive: true, force: true });
      }
      removeUnmentionedFiles(outDir, `${outDir}/${assetsDir}`);
    },
  };
}

// What the demo build's page may load: its own files, pictures written into it and the window.
const DEMO_POLICY = [
  "default-src 'self' data: blob:",
  "script-src 'self' 'unsafe-inline' 'unsafe-eval' blob:",
  "style-src 'self' 'unsafe-inline'",
  "connect-src 'self' data: blob: ipc: http://ipc.localhost",
].join("; ");

/**
 * The demo build (`VITE_HARBOR_DEMO=1`), only for taking pictures of the pages: see
 * src/lib/demo. Its script stands in the page before everything else, so that Harbor starts on
 * its storage and answers, and the native side is reached through it alone.
 */
function demoBuild(): Plugin {
  const nativeCall = "window.__TAURI_INTERNALS__.invoke(cmd, args, options)";
  return {
    name: "harbor-demo",
    enforce: "pre",
    config: () => ({ optimizeDeps: { exclude: ["@tauri-apps/api"] } }),
    transform(code, id) {
      if (!id.split("?")[0].endsWith("/@tauri-apps/api/core.js")) return null;
      if (!code.includes(nativeCall)) throw new Error("harbor-demo: no native call to guard");
      return {
        code: code.replace(nativeCall, "window.__harborDemo.invoke(cmd, args, options)"),
        map: null,
      };
    },
    transformIndexHtml: {
      order: "pre",
      async handler(html) {
        const output = await build({
          configFile: false,
          logLevel: "warn",
          resolve: { alias: { "@": "/src" } },
          build: {
            write: false,
            copyPublicDir: false,
            lib: { entry: "src/lib/demo/index.ts", formats: ["iife"], name: "harborDemo" },
          },
        });
        const script = [output].flat().flatMap((o) => ("output" in o ? o.output : []))[0];
        if (script?.type !== "chunk") throw new Error("harbor-demo: no script");
        return {
          // Connections opened ahead of time are connections too.
          html: html.replace(/<link rel="(?:preconnect|dns-prefetch)"[^>]*>\s*/g, ""),
          tags: [
            {
              tag: "meta",
              attrs: { "http-equiv": "Content-Security-Policy", content: DEMO_POLICY },
              injectTo: "head-prepend",
            },
            { tag: "script", children: script.code, injectTo: "head-prepend" },
          ],
        };
      },
    },
  };
}

export default defineConfig(({ mode }) => {
  const android = mode === "android" || process.env.HARBOR_TARGET === "android";
  const devHost = process.env.TAURI_DEV_HOST;
  // The Mac and Windows editions leave some files under public/ out of the build output. A
  // build made on either is that edition unless HARBOR_EDITION says otherwise; the native
  // side follows in scripts/tauri.mjs.
  const edition = process.env.HARBOR_EDITION ?? desktopEdition(process.platform);
  const lean = !android && edition !== "full";
  return {
    staged: { "*": "vp check --fix" },
    plugins: [
      react(),
      tailwindcss(),
      silenceMediapipeSourcemap(),
      servePublicMediapipe(),
      ...(lean ? [desktopEditionDiet()] : []),
      ...(process.env.VITE_HARBOR_DEMO === "1" ? [demoBuild()] : []),
    ],
    clearScreen: false,
    define: {
      __APP_VERSION__: JSON.stringify(pkg.version),
      __IS_BETA_BUILD__: JSON.stringify(process.env.HARBOR_CHANNEL === "beta"),
      __BUILD_ID__: JSON.stringify(
        process.env.HARBOR_BUILD_ID ||
          (() => {
            try {
              return execSync("git rev-parse --short HEAD").toString().trim();
            } catch {
              return "local";
            }
          })(),
      ),
      __BUILD_DATE__: JSON.stringify(new Date().toISOString().slice(0, 10)),
    },
    // Both entries ship. index-tv.html is what the TV window loads; index.html
    // exists only so web_server.rs has a page to hand the phone for /remote,
    // which the QR hand-off in onboarding depends on. Listing tv alone left the
    // phone staring at "web assets are not available in this build".
    // Vite 7 defaults to baseline-widely-available, a chrome107 floor. Android
    // TV sticks and Fire TV ship a System WebView well below that, and the
    // failure is a bare SyntaxError before React mounts, with no error surface
    // on a device you cannot open devtools on. Pin a floor the hardware meets.
    // This lowers syntax only; esbuild adds no API polyfills.
    ...(android
      ? {
          build: {
            target: "chrome87",
            rollupOptions: { input: { tv: "index-tv.html", main: "index.html" } },
          },
        }
      : {
          build: {
            rollupOptions: {
              input: { main: "index.html" },
            },
          },
        }),
    server: {
      host: devHost || "127.0.0.1",
      port: 1420,
      strictPort: true,
      ...(devHost ? { hmr: { protocol: "ws", host: devHost, port: 1421 } } : {}),
      watch: {
        ignored: [
          "**/src-tauri/**",
          "**/android-native/**",
          "**/android/**",
          "**/android-extension-compat/**",
          "**/.gradle/**",
          "**/target/**",
          "**/work/**",
          "**/scratchpad/**",
          "**/.firecrawl/**",
          "**/.diag/**",
          "**/_private/**",
        ],
      },
      proxy: Object.fromEntries(
        [
          "www.youtube.com",
          "kick.com",
          "graphql.anilist.co",
          "www.googleapis.com",
          "www.wikidata.org",
          "api.deepseek.com",
        ].map((host) => [
          `/api-proxy/${host}`,
          {
            target: `https://${host}`,
            changeOrigin: true,
            ...(["www.youtube.com", "kick.com"].includes(host)
              ? {
                  configure(proxy: HttpProxy.ProxyServer) {
                    proxy.on("proxyReq", (request) => {
                      // Public guide fetches are server-to-server, like native Harbor.
                      // Local webview fetch metadata describes our proxy, not the source.
                      for (const name of [
                        "origin",
                        "referer",
                        "sec-fetch-site",
                        "sec-fetch-mode",
                        "sec-fetch-dest",
                      ])
                        request.removeHeader(name);
                    });
                  },
                }
              : {}),
            rewrite: (path: string) => path.replace(`/api-proxy/${host}`, ""),
          },
        ]),
      ),
    },
    resolve: {
      alias: { "@": "/src" },
    },
    assetsInclude: ["**/*.onnx", "**/*.tflite"],
    optimizeDeps: {
      // Scan only app entries, not the installer or local HTML previews.
      entries: ["index.html", "index-tv.html"],
      // Reached only from a lazy route's own lazy child, so the scanner does not find it from an
      // entry. Discovered at runtime instead, it answers the first request with a 504 and a reload
      // the error boundary swallows, which strands that route until the dep cache is rebuilt.
      include: ["qrcode"],
      exclude: ["onnxruntime-web", "@mediapipe/tasks-vision"],
    },
    worker: { format: "es" },
  };
});
