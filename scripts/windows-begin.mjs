/*
 * windows-begin.mjs <harbor.exe> <clip> <out folder> <times> [busy]
 *
 * Starts Harbor anew that many times (a build with the `smoke` feature), plays the clip and
 * tells how long each took to show its first picture (src-tauri/src/smoke/begin.rs). With
 * `busy`, every core has other work meanwhile. A film that never shows is a failure.
 */
import { spawn } from "node:child_process";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { availableParallelism } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { run } from "./windows-smoke.mjs";

const STAGES = ["asked", "preloaded", "window", "file-loaded", "playback-restart", "moving"];

/** One row for the table. `atPlay` is what the playback check would have seen at its first look. */
export function row(told, report) {
  const first = told.first ?? {};
  const play = report?.steps?.find((step) => step.step === "play");
  return {
    ...Object.fromEntries([...STAGES, "picture"].map((name) => [name, first[name] ?? null])),
    atPlay: play ? (play.frameMean < 20 ? "black" : "picture") : "missing",
  };
}

/** How the rows came out, in one line each. */
export function summary(rows) {
  const never = rows.filter((one) => one.picture === null).length;
  const black = rows.filter((one) => one.atPlay === "black").length;
  const times = rows.flatMap((one) => one.picture ?? []).sort((a, b) => a - b);
  return { starts: rows.length, black, never, fastest: times[0], slowest: times.at(-1) };
}

async function main() {
  const [exe, clip, out, times, busy] = process.argv.slice(2);
  if (!(Number(times) > 0)) {
    throw new Error("usage: windows-begin.mjs <harbor.exe> <clip> <out folder> <times> [busy]");
  }
  const load = busy
    ? Array.from({ length: availableParallelism() }, () =>
        spawn(process.execPath, ["-e", "for (;;);"], { stdio: "ignore" }),
      )
    : [];
  const rows = [];
  try {
    for (let i = 1; i <= Number(times); i++) {
      const folder = join(out, String(i));
      await run(exe, clip, folder, { part: "begin" }).catch((error) =>
        console.log(`- start ${i}: ${error.message}`),
      );
      const read = (name) =>
        existsSync(join(folder, name)) ? JSON.parse(readFileSync(join(folder, name), "utf8")) : {};
      rows.push(row(read("begin.json"), read("result.json")));
    }
  } finally {
    for (const child of load) child.kill();
  }
  const found = summary(rows);
  console.table(rows);
  console.log(JSON.stringify(found));
  writeFileSync(join(out, "begin.json"), JSON.stringify({ busy: Boolean(busy), found, rows }));
  if (found.never > 0) throw new Error(`${found.never} films never showed a picture`);
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  main().catch((error) => {
    console.error(`[begin] ${error.message}`);
    process.exit(1);
  });
}
