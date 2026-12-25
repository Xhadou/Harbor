/* What fetching MSYS2's packages and pinning them have in common. */
import { execFileSync } from "node:child_process";
import { mkdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import zlib from "node:zlib";

export function packageUrl(repository, { name, version }) {
  return `${repository}${name}-${version}-any.pkg.tar.zst`;
}

/** Unpacks a .tar.zst in `folder`, or only `members` of it. */
export function unpack(bytes, folder, members = []) {
  if (!zlib.zstdDecompressSync) throw new Error("this needs Node 22.15 or later");
  mkdirSync(folder, { recursive: true });
  const archive = join(folder, "package.tar");
  writeFileSync(archive, zlib.zstdDecompressSync(bytes));
  // Windows' own tar: the one Git brings takes "C:" for the name of another computer.
  const tar =
    process.platform === "win32"
      ? join(process.env.SystemRoot ?? "C:\\Windows", "System32", "tar.exe")
      : "tar";
  execFileSync(tar, ["-xf", archive, "-C", folder, ...members], { stdio: "inherit" });
  rmSync(archive);
}

export async function inParallel(items, limit, work) {
  const queue = [...items];
  await Promise.all(
    Array.from({ length: limit }, async () => {
      while (queue.length) await work(queue.shift());
    }),
  );
}
