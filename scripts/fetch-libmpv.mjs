/*
 * fetch-libmpv.mjs
 *
 * Downloads mpv, ffmpeg and the libraries they share for a Windows build: MSYS2's packages, at
 * the versions windows-binaries.json pins (scripts/update-windows-pins.mjs moves them on).
 *   src-tauri/libmpv/*.dll                the player's library and every library behind it and
 *                                         behind the programs below, shipped beside harbor.exe
 *   src-tauri/libmpv/mpv.lib              what the linker needs, made from the DLL's own exports
 *   src-tauri/binaries/mpv-*.exe          mpv itself, which draws the pictures over the seek bar
 *   src-tauri/binaries/ff{mpeg,probe}-*.exe
 *
 * Does nothing on other systems, which link their own mpv. `--force` fetches everything anyway,
 * to look at the files or to link a Windows build from a Mac (needs Homebrew's llvm and lld).
 *
 * HARBOR_MSYS2_URL replaces the address of the packages; the checksums still decide.
 */
import { execFileSync } from "node:child_process";
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { exportedNames, importedNames, unmetLibraries } from "./pe.mjs";
import { checked, PINS } from "./windows-pins.mjs";
import { inParallel, packageUrl, unpack } from "./msys2.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const NATIVE = join(HERE, "..", "src-tauri");
const LIBRARIES = join(NATIVE, "libmpv");
const { packages, absent, windows } = PINS.msys2;
const LIBRARY = "libmpv-2.dll";

export const PROGRAMS = packages.flatMap(({ files }) => files.filter((f) => f.endsWith(".exe")));

function destination(file) {
  return file.endsWith(".exe")
    ? join(NATIVE, "binaries", file.replace(".exe", "-x86_64-pc-windows-msvc.exe"))
    : join(LIBRARIES, file);
}

async function download(url) {
  for (let attempt = 1; ; attempt += 1) {
    try {
      const response = await fetch(url, { redirect: "follow" });
      if (!response.ok) throw new Error(`${response.status} ${response.statusText}`);
      return Buffer.from(await response.arrayBuffer());
    } catch (error) {
      if (attempt === 4) throw new Error(`${url}: ${error.message}`, { cause: error });
      await new Promise((resolve) => setTimeout(resolve, attempt * 3000));
    }
  }
}

async function fetchPackage(entry) {
  const base = process.env.HARBOR_MSYS2_URL ?? PINS.msys2.repository;
  const bytes = checked(await download(packageUrl(base, entry)), entry.sha256);
  const work = mkdtempSync(join(tmpdir(), "harbor-msys2-"));
  try {
    unpack(
      bytes,
      work,
      entry.files.map((file) => `ucrt64/bin/${file}`),
    );
    for (const file of entry.files) copyFileSync(join(work, "ucrt64/bin", file), destination(file));
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
  console.log(`[libmpv] ${entry.name} ${entry.version}`);
}

/** A program of Visual Studio's compiler, which is only on PATH in a developer prompt. */
function visualStudio(program) {
  const root = process.env["ProgramFiles(x86)"] ?? "C:\\Program Files (x86)";
  const vswhere = join(root, "Microsoft Visual Studio", "Installer", "vswhere.exe");
  const query = [
    "-latest",
    "-products",
    "*",
    "-find",
    `VC\\Tools\\MSVC\\**\\Hostx64\\x64\\${program}`,
  ];
  const found = execFileSync(vswhere, query, { encoding: "utf8" }).trim().split(/\r?\n/).pop();
  if (!found) throw new Error(`${program} not found; install the Visual Studio C++ build tools`);
  return found;
}

function homebrew(formula, program) {
  const path = `/opt/homebrew/opt/${formula}/bin/${program}`;
  return existsSync(path) ? path : program;
}

const run = (program, args) => execFileSync(program, args, { stdio: "inherit" });

function writeImportLibrary() {
  const def = join(LIBRARIES, "mpv.def");
  const lib = join(LIBRARIES, "mpv.lib");
  const names = exportedNames(readFileSync(join(LIBRARIES, LIBRARY))).filter((name) =>
    name.startsWith("mpv_"),
  );
  if (!names.includes("mpv_create")) throw new Error("the DLL does not export mpv_create");
  writeFileSync(def, `LIBRARY ${LIBRARY}\nEXPORTS\n${names.map((n) => `  ${n}\n`).join("")}`);
  if (process.platform === "win32") {
    run(visualStudio("lib.exe"), ["/nologo", `/def:${def}`, "/machine:x64", `/out:${lib}`]);
  } else {
    run(homebrew("llvm", "llvm-dlltool"), ["-m", "i386:x86-64", "-d", def, "-l", lib]);
  }
  console.log(`[libmpv] wrote mpv.lib with ${names.length} exports`);
}

/** Builds windows-no-dvd.c under the name of each library that stays out. */
function writeStandIns() {
  const work = mkdtempSync(join(tmpdir(), "harbor-stand-in-"));
  const source = join(HERE, "windows-no-dvd.c");
  const object = join(work, "no-dvd.obj");
  const onWindows = process.platform === "win32";
  try {
    if (onWindows) run(visualStudio("cl.exe"), ["/nologo", "/c", "/O1", `/Fo${object}`, source]);
    else run("clang", ["--target=x86_64-pc-windows-msvc", "-Os", "-c", source, "-o", object]);
    const linker = onWindows ? visualStudio("link.exe") : homebrew("lld", "lld-link");
    for (const library of absent) {
      const wanted = new Set(
        [LIBRARY, ...PROGRAMS].flatMap(
          (file) => importedNames(readFileSync(destination(file))).get(library) ?? [],
        ),
      );
      const def = join(work, `${library}.def`);
      const lines = [...wanted].sort().map((name) => `  ${name}=no_dvd\n`);
      writeFileSync(def, `LIBRARY ${library}\nEXPORTS\n${lines.join("")}`);
      run(linker, [
        "/nologo",
        "/dll",
        "/noentry",
        "/nodefaultlib",
        "/machine:x64",
        "/Brepro",
        `/def:${def}`,
        `/implib:${join(work, "unused.lib")}`,
        `/out:${join(LIBRARIES, library)}`,
        object,
      ]);
    }
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}

/** One missing library keeps harbor.exe from starting, so nothing is left to the first launch. */
function checkLibraries() {
  const names = [...readdirSync(LIBRARIES).filter((name) => name.endsWith(".dll")), ...PROGRAMS];
  const files = new Map(names.map((name) => [name, readFileSync(destination(name))]));
  const { missing, unused } = unmetLibraries(files, [LIBRARY, ...PROGRAMS], windows);
  if (missing.length) throw new Error(`libraries missing:\n  ${missing.join("\n  ")}`);
  if (unused.length) throw new Error(`nothing asks for ${unused.join(", ")}`);
  const size = [...files.values()].reduce((sum, file) => sum + file.length, 0);
  console.log(`[libmpv] ${files.size} files, ${(size / 1e6).toFixed(0)} MB, none missing`);
}

async function main() {
  if (process.platform !== "win32" && !process.argv.includes("--force")) {
    console.log("[libmpv] not Windows, skipping (other systems link their own mpv)");
    return;
  }
  // Names the packages the files came from, so that a new pin replaces them.
  const stamp = join(LIBRARIES, "build.txt");
  const pinned = JSON.stringify(PINS.msys2);
  const wanted = [...packages.flatMap(({ files }) => files), ...absent, "mpv.lib"];
  if (
    existsSync(stamp) &&
    readFileSync(stamp, "utf8") === pinned &&
    wanted.every((file) => existsSync(destination(file)))
  ) {
    console.log("[libmpv] mpv, ffmpeg and their libraries already present");
    return;
  }
  rmSync(LIBRARIES, { recursive: true, force: true });
  mkdirSync(LIBRARIES, { recursive: true });
  mkdirSync(join(NATIVE, "binaries"), { recursive: true });
  await inParallel(packages, 6, fetchPackage);
  writeStandIns();
  writeImportLibrary();
  checkLibraries();
  writeFileSync(stamp, pinned);
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  main().catch((error) => {
    console.error(`[libmpv] ${error.message}`);
    process.exit(1);
  });
}
