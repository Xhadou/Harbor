/*
 * update-windows-pins.mjs
 *
 * Moves the Windows app to the newest mpv and ffmpeg in MSYS2: works out which libraries the
 * programs lead to, and writes the packages holding them into windows-binaries.json and the
 * source of each package into windows-sources.json. Run it by hand on a Mac or Linux, then:
 *
 *   python3 scripts/windows-third-party.py licenses
 *   python3 tests/test_windows_third_party.py && node --test tests/windows-binaries.test.mjs
 *
 * It says what has to follow by hand: the few sources that are named by commit.
 */
import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { inParallel, packageUrl, unpack } from "./msys2.mjs";
import { importedNames } from "./pe.mjs";
import { checked, PINS } from "./windows-pins.mjs";

const PREFIX = "mingw-w64-ucrt-x86_64-";
const SOURCE = "https://repo.msys2.org/mingw/sources/";
const ROOTS = { mpv: ["libmpv-2.dll", "mpv.exe"], ffmpeg: ["ffmpeg.exe", "ffprobe.exe"] };
// Where several packages offer a library, the one to take. This curl checks certificates
// against Windows' own list; the usual one looks for a file that only MSYS2 has.
const PREFERRED = ["zlib", "lua51", "curl-winssl", "libssh2-wincng", "libmodplug"];
// Packages with code that is built into the one named after them and leaves no library behind.
const BUILT_IN = {
  glslang: "shaderc",
  "spirv-tools": "shaderc",
  "spirv-headers": "shaderc",
  "python-glad": "libplacebo",
  fast_float: "libplacebo",
  xxhash: "libplacebo",
  "vulkan-headers": "ffmpeg",
  "amf-headers": "ffmpeg",
  "ffnvcodec-headers": "ffmpeg",
};
// Their source packages hold a project's whole history, more than all others together, so
// windows-sources.json names the commit instead: by hand, under "repositories".
const BY_COMMIT = ["whisper.cpp", "amf-headers"];
// What windows-third-party.py cannot see for itself: the crates of a package written in Rust,
// and license texts that are not at the top of the source.
const DETAILS = {
  librsvg: { cargo: { lock: "Cargo.lock", root: "librsvg-c" } },
  rav1e: { cargo: { lock: "Cargo.lock", root: "rav1e" } },
  libdovi: { cargo: { lock: "dolby_vision/Cargo.lock", root: "dolby_vision" } },
  freetype: { texts: ["docs/FTL.TXT", "docs/GPLv2.TXT"] },
  "libjpeg-turbo": { texts: ["README.ijg"] },
  "ffnvcodec-headers": {
    texts: ["include/ffnvcodec/dynlink_loader.h", "include/ffnvcodec/nvEncodeAPI.h"],
  },
};

const { repository, absent, windows } = PINS.msys2;
const file = (name) => fileURLToPath(new URL(name, import.meta.url));
const cache = file("../src-tauri/target/source-cache");
const work = mkdtempSync(join(tmpdir(), "harbor-pins-"));

/** Kept under the name windows-third-party.py looks for, which needs the same files next. */
async function download(url, keep) {
  const name = `${createHash("sha256").update(url).digest("hex").slice(0, 10)}-${url.split("/").pop()}`;
  const path = join(cache, name);
  if (keep && existsSync(path)) return readFileSync(path);
  const response = await fetch(url);
  if (!response.ok) throw new Error(`${url}: ${response.status} ${response.statusText}`);
  const bytes = Buffer.from(await response.arrayBuffer());
  if (keep) writeFileSync(path, bytes);
  return bytes;
}

function readDatabase(folder) {
  const known = new Map();
  for (const entry of readdirSync(folder)) {
    const text = readFileSync(join(folder, entry, "desc"), "utf8");
    const field = (name) => text.match(new RegExp(`%${name}%\\n([^]*?)\\n\\n`))?.[1] ?? "";
    known.set(field("NAME"), {
      name: field("NAME"),
      version: field("VERSION"),
      base: field("BASE"),
      sha256: field("SHA256SUM"),
      license: field("LICENSE").replaceAll("spdx:", "").split("\n").join(" AND "),
      programs: readFileSync(join(folder, entry, "files"), "utf8")
        .split("\n")
        .filter((path) => /^ucrt64\/bin\/[^/]+\.(dll|exe)$/i.test(path))
        .map((path) => path.split("/").pop()),
    });
  }
  return known;
}

/** Which package holds each library, by its name in small letters. */
function ownersOf(known) {
  const rank = ({ name }) => {
    const at = PREFERRED.indexOf(name.slice(PREFIX.length));
    return at < 0 ? PREFERRED.length : at;
  };
  const owners = new Map();
  for (const entry of [...known.values()].sort((a, b) => rank(a) - rank(b))) {
    for (const program of entry.programs) {
      if (!owners.has(program.toLowerCase())) owners.set(program.toLowerCase(), [entry, program]);
    }
  }
  return owners;
}

async function resolve(known) {
  const owners = ownersOf(known);
  const outside = new Set([...absent, ...windows]);
  const shipped = new Map();
  let queue = Object.entries(ROOTS).flatMap(([name, programs]) =>
    programs.map((program) => [known.get(PREFIX + name), program]),
  );
  while (queue.length) {
    const fresh = new Set(queue.map(([entry]) => entry).filter((entry) => !shipped.has(entry)));
    await inParallel(fresh, 6, async (entry) => {
      shipped.set(entry, new Set());
      const bytes = checked(await download(packageUrl(repository, entry)), entry.sha256);
      unpack(bytes, join(work, entry.name));
    });
    const next = [];
    for (const [entry, program] of queue) {
      if (shipped.get(entry).has(program)) continue;
      shipped.get(entry).add(program);
      const content = readFileSync(join(work, entry.name, "ucrt64/bin", program));
      for (const library of importedNames(content).keys()) {
        const name = library.toLowerCase();
        if (outside.has(name) || /^(api|ext)-ms-/.test(name)) continue;
        if (!owners.has(name)) throw new Error(`${program} needs ${library}, which no package has`);
        next.push(owners.get(name));
      }
    }
    queue = next;
  }
  return shipped;
}

/** The version of a package that was installed while `entry` was built. */
function versionUsed(entry, name) {
  const built = readFileSync(join(work, entry.name, ".BUILDINFO"), "utf8");
  const line = built
    .split("\n")
    .find((l) => new RegExp(`^installed = ${PREFIX}${name}-\\d`).test(l));
  if (!line) throw new Error(`${entry.name} was built without ${name}`);
  return line.slice(`installed = ${PREFIX}${name}-`.length).replace(/-[^-]+$/, "");
}

async function sourcesOf(shipped, known, byCommit) {
  const sources = new Map();
  const add = (entry, version, packages) => {
    const url = `${SOURCE}${entry.base}-${version}.src.tar.zst`;
    const name = entry.base.replace("mingw-w64-", "");
    const source = sources.get(url) ?? {
      name,
      version,
      license: entry.license,
      in: ["msys2"],
      url,
      sha256: "",
      ...DETAILS[name],
      packages: [],
    };
    source.packages.push(...packages);
    sources.set(url, source);
  };
  for (const entry of shipped.keys()) add(entry, entry.version, [entry.name]);
  for (const [name, user] of Object.entries(BUILT_IN)) {
    add(known.get(PREFIX + name), versionUsed(known.get(PREFIX + user), name), []);
  }
  const wanted = [...sources.values()].filter(({ name }) => !BY_COMMIT.includes(name));
  for (const { name, version } of sources.values()) {
    if (
      BY_COMMIT.includes(name) &&
      !byCommit.some((s) => s.name === name && s.version === version)
    ) {
      console.warn(`[pins] name the commit of ${name} ${version} in windows-sources.json by hand`);
    }
  }
  await inParallel(wanted, 4, async (source) => {
    source.sha256 = createHash("sha256")
      .update(await download(source.url, true))
      .digest("hex");
    source.packages.sort();
    if (!source.packages.length) delete source.packages;
    console.log(`[pins] source of ${source.name} ${source.version}`);
  });
  return wanted.sort((a, b) => (a.name < b.name ? -1 : 1));
}

function save(name, value) {
  writeFileSync(file(name), `${JSON.stringify(value, null, 2)}\n`);
}

try {
  mkdirSync(cache, { recursive: true });
  unpack(await download(`${repository}ucrt64.files`), join(work, "database"));
  const known = readDatabase(join(work, "database"));
  const shipped = await resolve(known);
  PINS.msys2.packages = [...shipped]
    .map(([{ name, version, sha256 }, files]) => ({
      name,
      version,
      sha256,
      files: [...files].sort(),
    }))
    .sort((a, b) => (a.name < b.name ? -1 : 1));
  const sources = JSON.parse(readFileSync(file("windows-sources.json"), "utf8"));
  sources.files = [
    ...(await sourcesOf(shipped, known, sources.repositories)),
    ...sources.files.filter((source) => !source.url.startsWith(SOURCE)),
  ];
  save("windows-binaries.json", PINS);
  save("windows-sources.json", sources);
  console.log(`[pins] ${PINS.msys2.packages.length} packages`);
} finally {
  rmSync(work, { recursive: true, force: true });
}
