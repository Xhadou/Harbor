/*
 * fetch-libmpv.mjs
 *
 * Downloads the mpv a Windows build needs, from pinned builds:
 *   src-tauri/libmpv/libmpv-2.dll   the player's library, shipped beside harbor.exe
 *   src-tauri/libmpv/vulkan-1.dll   asked for by that library; Windows itself has none, only
 *                                   the drivers of most graphics cards bring it
 *   src-tauri/libmpv/mpv.lib        what the linker needs, made from the DLL's own exports
 *   src-tauri/binaries/mpv-*.exe    mpv itself, which draws the pictures over the seek bar
 *
 * Does nothing on other systems, which link their own mpv. `--force` fetches the library
 * anyway, to look at the DLL or to link a Windows build from a Mac (needs Homebrew's llvm).
 *
 * HARBOR_LIBMPV_URL and HARBOR_MPV_URL replace the addresses; the checksums still decide.
 */
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const BUILD = "20261210-git-afd386480c";
const RELEASE = "https://github.com/shinchiro/mpv-winbuild-cmake/releases/download/20261210";
const LIBRARY = {
  url: process.env.HARBOR_LIBMPV_URL ?? `${RELEASE}/mpv-dev-x86_64-${BUILD}.7z`,
  sha256: "9f7cb0c52e4e1297aa5ab2e33fe59273b81646a8d93b9361042d8d4c875d3af5",
  members: ["libmpv-2.dll"],
};
const PLAYER = {
  url: process.env.HARBOR_MPV_URL ?? `${RELEASE}/mpv-x86_64-${BUILD}.7z`,
  sha256: "f91b579ecbbf620c7dcd4de100e5a79589fb5ea224e9d2e95c78c792d5eea63a",
  members: ["mpv.exe"],
};
const VULKAN_BUILD = "1.4.370.0";
const VULKAN_FOLDER = `VulkanRT-X64-${VULKAN_BUILD}-Components`;
const VULKAN = {
  url: `https://sdk.lunarg.com/sdk/download/${VULKAN_BUILD}/windows/${VULKAN_FOLDER}.zip`,
  sha256: "c6da9e9a9cd77302e93fa4d1c5e1bbe7587abad80108d5dbebebe0d9ee9dd82f",
  members: [`${VULKAN_FOLDER}/x64/vulkan-1.dll`, `${VULKAN_FOLDER}/VulkanRT-License.txt`],
};

/** The names a 64-bit DLL exports, in the order of its name table. */
export function exportedNames(dll) {
  const pe = dll.readUInt32LE(0x3c);
  if (dll.toString("latin1", pe, pe + 4) !== "PE\0\0") throw new Error("not a Windows library");
  const sections = dll.readUInt16LE(pe + 6);
  const optional = pe + 24;
  if (dll.readUInt16LE(optional) !== 0x20b) throw new Error("not a 64-bit library");
  const table = optional + dll.readUInt16LE(pe + 20);
  const offset = (rva) => {
    for (let i = 0; i < sections; i += 1) {
      const at = table + i * 40;
      const start = dll.readUInt32LE(at + 12);
      if (rva >= start && rva < start + dll.readUInt32LE(at + 16)) {
        return rva - start + dll.readUInt32LE(at + 20);
      }
    }
    throw new Error("address outside every section");
  };
  const directory = offset(dll.readUInt32LE(optional + 112));
  const count = dll.readUInt32LE(directory + 24);
  const names = offset(dll.readUInt32LE(directory + 32));
  return Array.from({ length: count }, (_, i) => {
    const from = offset(dll.readUInt32LE(names + i * 4));
    return dll.toString("latin1", from, dll.indexOf(0, from));
  });
}

async function download({ url, sha256 }) {
  console.log(`[libmpv] fetching ${url}`);
  const response = await fetch(url, { redirect: "follow" });
  if (!response.ok) {
    throw new Error(`download failed (${response.status} ${response.statusText})`);
  }
  const bytes = Buffer.from(await response.arrayBuffer());
  const got = createHash("sha256").update(bytes).digest("hex");
  if (got !== sha256) throw new Error(`checksum mismatch (expected ${sha256}, got ${got})`);
  return bytes;
}

/** Copies files out of a checked archive, unpacked in a folder of its own. */
async function unpack(source, ...targets) {
  const work = mkdtempSync(join(tmpdir(), "harbor-libmpv-"));
  try {
    const archive = join(work, "archive.7z");
    writeFileSync(archive, await download(source));
    const out = join(work, "out");
    mkdirSync(out);
    if (process.platform === "win32") {
      execFileSync("7z", ["x", "-y", `-o${out}`, archive, ...source.members], { stdio: "inherit" });
    } else {
      execFileSync("tar", ["-xf", archive, "-C", out, ...source.members], { stdio: "inherit" });
    }
    source.members.forEach((member, i) => copyFileSync(join(out, member), targets[i]));
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}

/** Visual Studio's lib.exe, which is only on PATH in a developer prompt. */
function visualStudioLib() {
  const root = process.env["ProgramFiles(x86)"] ?? "C:\\Program Files (x86)";
  const vswhere = join(root, "Microsoft Visual Studio", "Installer", "vswhere.exe");
  const query = [
    "-latest",
    "-products",
    "*",
    "-find",
    "VC\\Tools\\MSVC\\**\\Hostx64\\x64\\lib.exe",
  ];
  const found = execFileSync(vswhere, query, { encoding: "utf8" }).trim().split(/\r?\n/).pop();
  if (!found) throw new Error("lib.exe not found; install the Visual Studio C++ build tools");
  return found;
}

function llvmDlltool() {
  const homebrew = "/opt/homebrew/opt/llvm/bin/llvm-dlltool";
  return existsSync(homebrew) ? homebrew : "llvm-dlltool";
}

function writeImportLibrary(folder) {
  const def = join(folder, "mpv.def");
  const lib = join(folder, "mpv.lib");
  const names = exportedNames(readFileSync(join(folder, "libmpv-2.dll"))).filter((name) =>
    name.startsWith("mpv_"),
  );
  if (!names.includes("mpv_create")) throw new Error("the DLL does not export mpv_create");
  writeFileSync(def, `LIBRARY libmpv-2.dll\nEXPORTS\n${names.map((n) => `  ${n}\n`).join("")}`);
  if (process.platform === "win32") {
    execFileSync(visualStudioLib(), ["/nologo", `/def:${def}`, "/machine:x64", `/out:${lib}`], {
      stdio: "inherit",
    });
  } else {
    execFileSync(llvmDlltool(), ["-m", "i386:x86-64", "-d", def, "-l", lib], { stdio: "inherit" });
  }
  console.log(`[libmpv] wrote mpv.lib with ${names.length} exports`);
}

async function main() {
  const windows = process.platform === "win32";
  if (!windows && !process.argv.includes("--force")) {
    console.log("[libmpv] not Windows, skipping (other systems link their own mpv)");
    return;
  }
  const native = join(dirname(fileURLToPath(import.meta.url)), "..", "src-tauri");
  const folder = join(native, "libmpv");
  // Names the build the files came from, so that a new pin replaces them.
  const stamp = join(folder, "build.txt");
  const current = (key, ...files) =>
    files.every((file) => existsSync(file)) &&
    existsSync(stamp) &&
    readFileSync(stamp, "utf8").includes(key);

  const dll = join(folder, "libmpv-2.dll");
  const vulkan = join(folder, "vulkan-1.dll");
  const licence = join(folder, "vulkan-1-license.txt");
  const shipped = `${LIBRARY.sha256}\n${VULKAN.sha256}\n`;
  if (current(shipped, dll, vulkan, licence, join(folder, "mpv.lib"))) {
    console.log("[libmpv] libmpv-2.dll already present");
  } else {
    rmSync(folder, { recursive: true, force: true });
    mkdirSync(folder, { recursive: true });
    await unpack(LIBRARY, dll);
    await unpack(VULKAN, vulkan, licence);
    writeImportLibrary(folder);
    writeFileSync(stamp, shipped);
  }

  if (!windows) return;
  const player = join(native, "binaries", "mpv-x86_64-pc-windows-msvc.exe");
  if (current(PLAYER.sha256, player)) {
    console.log("[libmpv] mpv.exe already present");
  } else {
    mkdirSync(dirname(player), { recursive: true });
    await unpack(PLAYER, player);
    writeFileSync(stamp, `${shipped}${PLAYER.sha256}\n`);
  }
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  main().catch((error) => {
    console.error(`[libmpv] ${error.message}`);
    process.exit(1);
  });
}
