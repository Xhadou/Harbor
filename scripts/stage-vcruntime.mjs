/*
 * stage-vcruntime.mjs
 *
 * Copies Microsoft's C++ runtime from Visual Studio to src-tauri/vcruntime/, so that it ships
 * beside harbor.exe. The speech library inside Harbor needs it and a new Windows does not have
 * it. Does nothing on other systems.
 */
import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

// The speech library asks for the first two, and those ask for the others.
export const RUNTIME_FILES = [
  "msvcp140.dll",
  "msvcp140_1.dll",
  "vcruntime140.dll",
  "vcruntime140_1.dll",
];

/** The folder of the newest 64-bit runtime that Visual Studio offers for shipping. */
function redistributables() {
  const root = process.env["ProgramFiles(x86)"] ?? "C:\\Program Files (x86)";
  const vswhere = join(root, "Microsoft Visual Studio", "Installer", "vswhere.exe");
  const pattern = "VC\\Redist\\MSVC\\*\\x64\\Microsoft.VC*.CRT\\msvcp140.dll";
  const query = ["-latest", "-products", "*", "-find", pattern];
  const found = execFileSync(vswhere, query, { encoding: "utf8" }).trim().split(/\r?\n/);
  const newest = found
    .filter(Boolean)
    .sort((a, b) => a.localeCompare(b, "en", { numeric: true }))
    .pop();
  if (!newest) throw new Error("not found; install the Visual Studio C++ build tools");
  return dirname(newest);
}

function main() {
  if (process.platform !== "win32") {
    console.log("[vcruntime] not Windows, skipping");
    return;
  }
  const from = redistributables();
  const folder = join(dirname(fileURLToPath(import.meta.url)), "..", "src-tauri", "vcruntime");
  mkdirSync(folder, { recursive: true });
  for (const name of RUNTIME_FILES) copyFileSync(join(from, name), join(folder, name));
  console.log(`[vcruntime] copied from ${from}`);
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  try {
    main();
  } catch (error) {
    console.error(`[vcruntime] ${error.message}`);
    process.exit(1);
  }
}
