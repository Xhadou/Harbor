/* The exact builds the Windows app ships, and the check every download of them has to pass. */
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";

export const PINS = JSON.parse(
  readFileSync(new URL("./windows-binaries.json", import.meta.url), "utf8"),
);

export function checked(bytes, sha256) {
  const got = createHash("sha256").update(bytes).digest("hex");
  if (got !== sha256) throw new Error(`checksum mismatch (expected ${sha256}, got ${got})`);
  return bytes;
}
