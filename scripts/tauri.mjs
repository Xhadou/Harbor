#!/usr/bin/env node
// Preserve the usual pnpm tauri interface.
import { spawn } from "node:child_process";
import { createRequire } from "node:module";
import { addDesktopEditionArgs, desktopEdition, shouldBuildDesktopEdition } from "./tauri-args.mjs";

const require = createRequire(import.meta.url);
const cli = require.resolve("@tauri-apps/cli/tauri.js");
const ownEdition = shouldBuildDesktopEdition(process.platform, process.argv.slice(2), process.env);
const args = ownEdition ? addDesktopEditionArgs(process.argv.slice(2)) : process.argv.slice(2);
// The frontend build Tauri starts reads the same choice (vite.config.ts).
const env = ownEdition
  ? { ...process.env, HARBOR_EDITION: desktopEdition(process.platform) }
  : process.env;

const child = spawn(process.execPath, [cli, ...args], {
  stdio: "inherit",
  cwd: process.cwd(),
  env,
});
child.on("error", (error) => {
  console.error("Unable to start Tauri:", error.message);
  process.exitCode = 1;
});
child.on("exit", (code, signal) => {
  process.exitCode = code ?? (signal ? 1 : 0);
});
