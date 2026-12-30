import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { JSDOM } from "jsdom";
import * as jsx from "react/jsx-runtime";
import * as react from "react";
import ts from "typescript";
import type * as Panel from "../src/views/settings/storage-panel.tsx";

// The downloads are read while their store is loaded, so the page and they have to be there first.
const dom = new JSDOM("", { url: "http://localhost/", pretendToBeVisual: true });
for (const name of [
  "document",
  "localStorage",
  "HTMLElement",
  "Element",
  "Node",
  "Event",
  "CustomEvent",
  "requestAnimationFrame",
  "cancelAnimationFrame",
])
  Reflect.set(globalThis, name, Reflect.get(dom.window, name));
Object.assign(globalThis, { window: dom.window, IS_REACT_ACT_ENVIRONMENT: true });
dom.window.matchMedia = () =>
  ({ matches: true, addEventListener() {}, removeEventListener() {} }) as unknown as MediaQueryList;
const act = (run: () => unknown) => react.act(async () => void (await run()));

const film = (id: string, savedBy: string) => ({
  id,
  metaId: id,
  title: `Film ${id}`,
  subtitle: null,
  poster: null,
  season: null,
  episode: null,
  streamLabel: null,
  url: "http://127.0.0.1/x",
  path: `D:\\Films\\${id}.mkv`,
  status: "done",
  receivedBytes: 2e9,
  totalBytes: 2e9,
  ratio: 1,
  bytesPerSec: 0,
  error: null,
  startedAt: 1,
  savedBy,
});
localStorage.setItem("harbor.downloads.v1", JSON.stringify([film("a", "p1"), film("b", "p2")]));

const calls: string[] = [];
const answers: Record<string, (args: Record<string, string[] & string>) => unknown> = {
  storage_sizes: ({ files }) => ({
    files: files.map((path) => (path.endsWith(".mkv") ? 2e9 : null)),
    streamCache: 1e9,
    free: 5e9,
  }),
  harbor_download_dir: () => "D:\\Films",
  thumb_cache_size: () => ({ bytes: 1e8, files: 3 }),
  temp_usage_bytes: () => 1e8,
  temp_clear: () => null,
  clear_thumb_cache: () => null,
  clear_playback_disk_cache: () => null,
  torrent_engine_hard_reset: () => ({ ready: true }),
};
Object.assign(window, {
  __TAURI_INTERNALS__: {
    metadata: { currentWindow: { label: "main" }, currentWebview: { label: "main" } },
    transformCallback: () => 1,
    invoke: async (command: string, args: never) => {
      calls.push(command);
      if (!(command in answers)) throw new Error(`not answered here: ${command}`);
      return answers[command](args);
    },
  },
  __TAURI_OS_PLUGIN_INTERNALS__: { platform: "windows" },
});

const { createRoot } = await import("react-dom/client");
const { SettingsProvider } = await import("../src/lib/settings.tsx");

type Children = { children?: react.ReactNode };
const Plain = ({ children }: Children) => <div>{children}</div>;
const removed: string[] = [];

/** The page itself with its real sizes and caches. What Node cannot load (the settings' own
 * parts read their files through Vite) is a plain stand-in. */
async function panel() {
  const file = new URL("../src/views/settings/storage-panel.tsx", import.meta.url);
  const { outputText } = ts.transpileModule(readFileSync(file, "utf8"), {
    compilerOptions: {
      target: ts.ScriptTarget.ES2022,
      module: ts.ModuleKind.CommonJS,
      jsx: ts.JsxEmit.ReactJSX,
    },
  });
  const parts: Record<string, unknown> = {
    react,
    "react/jsx-runtime": jsx,
    "@/lib/profiles": { useActiveKid: () => null },
    "@/lib/view": { useView: () => ({ player: null }) },
    "@/lib/download/making-room": {
      noteWatched() {},
      playingIds: () => new Set(),
      savedByOthers: (ids: string[]) => ids.includes("b"),
      savedFilms: () =>
        ["a", "b"]
          .filter((id) => !removed.includes(id))
          .map((id) => ({ id, title: id, name: `Film ${id}`, bytes: 2e9 })),
      watchedToDelete: () => [],
      removeDownloads: async (ids: string[]) => {
        removed.push(...ids);
        return { succeeded: ids, skipped: [], failed: [] };
      },
    },
    "./icons": { Check: () => null, Loader2: () => null, Trash2: () => null },
    "./kit": {
      ModalButton: ({ onClick, children }: Children & { onClick: () => void }) => (
        <button onClick={onClick}>{children}</button>
      ),
      ROW_ACTION: "plain",
      ROW_ACTION_DANGER: "danger",
      SettingGroup: Plain,
      SettingRow: Plain,
      SettingsModal: ({
        open,
        title,
        actions,
        children,
      }: Children & { open: boolean; title: string; actions: react.ReactNode }) =>
        open ? (
          <div role="dialog">
            <h2>{title}</h2>
            {children}
            {actions}
          </div>
        ) : null,
    },
    "./shared": { Section: Plain },
    "./storage/downloads-list": {
      DownloadsList: ({ onDelete }: { onDelete: (ids: string[], name: string) => void }) => (
        <button onClick={() => onDelete(["a"], "Film a")}>Delete Film a</button>
      ),
    },
    "./player-panel/p2p-advanced-section": { StreamCacheSection: () => null },
  };
  for (const [, name] of outputText.matchAll(/require\("([^"]+)"\)/g))
    parts[name] ??= await import(name.replace("./", "@/views/settings/"));
  const module = { exports: {} };
  new Function("require", "module", "exports", outputText)(
    (name: string) => parts[name],
    module,
    module.exports,
  );
  return (module.exports as typeof Panel).StoragePanel;
}

const GOES = /delete|clear|reset/;
const button = (name: string, within: ParentNode = document) => {
  const found = [...within.querySelectorAll<HTMLButtonElement>("button")].find((b) =>
    (b.getAttribute("aria-label") ?? b.textContent)!.startsWith(name),
  );
  assert.ok(found, name);
  return found;
};
const dialog = () => document.querySelector('[role="dialog"]')!;
const press = (target: HTMLElement) =>
  act(async () => {
    target.click();
    await new Promise((done) => setTimeout(done, 50));
  });

test("Cancel leaves the caches as well as the downloads, and Delete takes both", async () => {
  const StoragePanel = await panel();
  const host = document.body.appendChild(document.createElement("div"));
  const root = createRoot(host);
  await act(async () => {
    root.render(
      <SettingsProvider>
        <StoragePanel />
      </SettingsProvider>,
    );
    await new Promise((done) => setTimeout(done, 100));
  });

  await press(button("Downloads"));
  await press(button("Clear 5.2 GB"));
  assert.match(dialog().textContent!, /Delete 2 downloads, 4 GB\?/);
  assert.match(dialog().textContent!, /Some of these were saved by other profiles\./);
  await press(button("Cancel", dialog()));
  assert.equal(dialog(), null);
  assert.deepEqual(
    calls.filter((command) => GOES.test(command)),
    [],
  );
  assert.deepEqual(removed, []);

  // My own only: nothing is said of others.
  await press(button("Delete Film a"));
  assert.doesNotMatch(dialog().textContent!, /other profiles/);
  await press(button("Cancel", dialog()));

  await press(button("Clear 5.2 GB"));
  await press(button("Delete", dialog()));
  const gone = calls.filter((command) => GOES.test(command));
  for (const command of ["torrent_engine_hard_reset", "clear_thumb_cache", "temp_clear"])
    assert.ok(gone.includes(command), command);
  assert.deepEqual(removed.sort(), ["a", "b"]);

  // Nothing watched, nothing ticked: only then a button is off.
  assert.ok(button("0 MB").disabled);
  await act(async () => root.unmount());
});
