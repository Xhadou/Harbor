import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

test("Whisper model has explicit download, status, remove and integrity verification", () => {
  const rust = read("src-tauri/src/asr_model.rs");
  const commands = read("src-tauri/src/lib.rs");
  const panel = read("src/views/settings/whisper-model-row.tsx");
  const syncPanel = read("src/views/settings/autosync-panel.tsx");
  for (const name of ["asr_model_status", "asr_model_download", "asr_model_remove"]) {
    assert.match(rust, new RegExp(`fn ${name}\\(`));
    assert.match(commands, new RegExp(`asr_model::${name}`));
    assert.match(panel, new RegExp(`"${name}"`));
  }
  assert.match(rust, /MODEL_WRITE_LOCK/);
  assert.match(rust, /MODEL_SHA256/);
  assert.match(rust, /speech model failed integrity verification/);
  assert.match(rust, /std::fs::rename\(&part, &dest\)/);
  assert.match(rust, /asr_model_path\(app\)/);
  assert.doesNotMatch(
    rust.split("pub async fn asr_ensure_model")[1]?.split("#\[tauri::command\]")[0] ?? "",
    /\.get\(MODEL_URL/,
  );
  assert.match(panel, /listen<\[number, number\]>\("asr-model:\/\/progress"/);
  assert.match(panel, /<progress\b/);
  assert.match(syncPanel, /<MoonshineModelRow \/>/);
});
