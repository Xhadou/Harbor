/*
 * What a Windows update needs beside the installer, for windows-update-artifacts.sh (a release)
 * and windows-update-test.ps1 (the test on GitHub's machine):
 *
 *   windows-update-manifest.mjs installer <setup.exe>
 *       refuses anything but this app's installer and prints its version
 *   windows-update-manifest.mjs program <harbor-windows.exe> <public key> <feed>
 *       refuses a program that would look elsewhere for its updates or accept another key
 *   windows-update-manifest.mjs write <setup.exe> <setup.exe.sig> <public key> <url> <latest.json> [notes.md]
 *       checks the signature the way the app will and writes the feed
 */
import { createHash, createPublicKey, verify } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const PRODUCT = "Harbor for Windows";
const MAC_FEED = "releases/latest/download/latest.json";

/** A text of the version block every Windows program carries: name, zero, padding, value. */
function versionText(bytes, name) {
  const key = Buffer.from(`${name}\0`, "utf16le");
  const at = bytes.indexOf(key);
  if (at < 0) return null;
  let start = at + key.length;
  while (start + 1 < bytes.length && bytes.readUInt16LE(start) === 0) start += 2;
  let end = start;
  while (end + 1 < bytes.length && bytes.readUInt16LE(end) !== 0) end += 2;
  return bytes.toString("utf16le", start, end).trim();
}

/** The version of an installer of this app; throws for any other file. */
export function installerVersion(bytes) {
  if (bytes.toString("latin1", 0, 2) !== "MZ") throw new Error("not a Windows program");
  if (!bytes.includes("NullsoftInst")) throw new Error("not an installer made by NSIS");
  const product = versionText(bytes, "ProductName");
  if (product !== PRODUCT) throw new Error(`the installer of "${product}", not of "${PRODUCT}"`);
  const version = versionText(bytes, "ProductVersion");
  if (!/^\d+\.\d+\.\d+$/.test(version ?? "")) throw new Error(`a version of "${version}"`);
  return version;
}

/** Throws unless the program looks for updates at `feed` and accepts only `publicKey`. */
export function checkProgram(bytes, publicKey, feed) {
  if (!publicKey) throw new Error("tauri.windows.conf.json has no update key yet");
  if (!bytes.includes(publicKey)) {
    throw new Error("the program was built without this update key: it could never update again");
  }
  if (!bytes.includes(feed)) throw new Error(`the program does not look for updates at ${feed}`);
  if (bytes.includes(MAC_FEED)) throw new Error("the program looks at the Mac's updates");
}

const lines = (base64) => Buffer.from(base64.trim(), "base64").toString("utf8").split("\n");

/** Checks a Tauri (minisign) signature as the updater does; throws when it would refuse it. */
export function checkSignature(bytes, signature, publicKey) {
  const key = Buffer.from(lines(publicKey)[1] ?? "", "base64");
  const [, main, trusted, global] = lines(signature);
  const signed = Buffer.from(main ?? "", "base64");
  if (key.length !== 42) throw new Error("not a public update key");
  if (signed.length !== 74) throw new Error("not a signature of an update");
  if (!signed.subarray(2, 10).equals(key.subarray(2, 10))) {
    throw new Error("signed with another key than the app accepts");
  }
  const ed25519 = createPublicKey({
    key: { kty: "OKP", crv: "Ed25519", x: key.subarray(10).toString("base64url") },
    format: "jwk",
  });
  const algorithm = signed.toString("latin1", 0, 2);
  const message = algorithm === "ED" ? createHash("blake2b512").update(bytes).digest() : bytes;
  const signatureBytes = signed.subarray(10);
  const comment = Buffer.from((trusted ?? "").replace(/^trusted comment: /, "").trimEnd());
  const sound =
    verify(null, message, ed25519, signatureBytes) &&
    verify(
      null,
      Buffer.concat([signatureBytes, comment]),
      ed25519,
      Buffer.from(global ?? "", "base64"),
    );
  if (!sound) throw new Error("the signature does not belong to this installer");
}

export function manifest({ version, url, signature, notes = "", date = new Date() }) {
  const entry = { signature: signature.trim(), url };
  return {
    version,
    notes: notes.trim(),
    pub_date: date.toISOString(),
    // The app asks for "<os>-<arch>-<installer>" first and falls back to "<os>-<arch>".
    platforms: { "windows-x86_64-nsis": entry, "windows-x86_64": entry },
  };
}

function main([command, ...args]) {
  const text = (path) => readFileSync(path, "utf8");
  if (command === "installer" && args.length === 1) {
    return installerVersion(readFileSync(args[0]));
  }
  if (command === "program" && args.length === 3) {
    checkProgram(readFileSync(args[0]), args[1], args[2]);
    return "the program updates from the Windows feed with this key";
  }
  if (command === "write" && args.length >= 5) {
    const [installer, signaturePath, publicKey, url, out, notes] = args;
    const bytes = readFileSync(installer);
    const signature = text(signaturePath);
    checkSignature(bytes, signature, publicKey);
    const feed = manifest({
      version: installerVersion(bytes),
      url,
      signature,
      notes: notes ? text(notes) : "",
    });
    writeFileSync(out, `${JSON.stringify(feed, null, 2)}\n`);
    return out;
  }
  throw new Error("usage: see the top of windows-update-manifest.mjs");
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    console.log(main(process.argv.slice(2)));
  } catch (error) {
    console.error(`windows-update-manifest: ${error.message}`);
    process.exitCode = 1;
  }
}
