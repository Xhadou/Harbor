/* Reads which functions a 64-bit Windows program or DLL offers and which it asks others for. */

function image(file) {
  const pe = file.readUInt32LE(0x3c);
  if (file.toString("latin1", pe, pe + 4) !== "PE\0\0") throw new Error("not a Windows library");
  const sections = file.readUInt16LE(pe + 6);
  const optional = pe + 24;
  if (file.readUInt16LE(optional) !== 0x20b) throw new Error("not a 64-bit library");
  const table = optional + file.readUInt16LE(pe + 20);
  const offset = (rva) => {
    for (let i = 0; i < sections; i += 1) {
      const at = table + i * 40;
      const start = file.readUInt32LE(at + 12);
      if (rva >= start && rva < start + file.readUInt32LE(at + 16)) {
        return rva - start + file.readUInt32LE(at + 20);
      }
    }
    throw new Error("address outside every section");
  };
  const text = (rva) => {
    const from = offset(rva);
    return file.toString("latin1", from, file.indexOf(0, from));
  };
  const directory = (index) => file.readUInt32LE(optional + 112 + index * 8);
  return { directory, offset, text };
}

/** The names a DLL exports, in the order of its name table. */
export function exportedNames(file) {
  const { directory, offset, text } = image(file);
  const exports = offset(directory(0));
  const names = offset(file.readUInt32LE(exports + 32));
  return Array.from({ length: file.readUInt32LE(exports + 24) }, (_, i) =>
    text(file.readUInt32LE(names + i * 4)),
  );
}

/**
 * The libraries a file names and the functions it takes from each, also those it loads only
 * when it needs them. A function taken by number is left out.
 */
export function importedNames(file) {
  const { directory, offset, text } = image(file);
  const imports = new Map();
  // Each table: its number, the size of an entry, where the library's name and functions stand.
  for (const [index, size, nameAt, functionsAt] of [
    [1, 20, 12, 0],
    [13, 32, 4, 16],
  ]) {
    if (!directory(index)) continue;
    for (let at = offset(directory(index)); file.readUInt32LE(at + nameAt); at += size) {
      const functions = [];
      const list = file.readUInt32LE(at + functionsAt) || file.readUInt32LE(at + 16);
      for (let entry = offset(list); ; entry += 8) {
        const value = file.readBigUInt64LE(entry);
        if (!value) break;
        if (value < 1n << 63n) functions.push(text(Number(value) + 2));
      }
      imports.set(text(file.readUInt32LE(at + nameAt)), functions);
    }
  }
  return imports;
}

/**
 * Follows the libraries `roots` name through `files` (name -> content). Hands over what is named
 * but neither there nor in `windows`, and what is there but never named.
 */
export function unmetLibraries(files, roots, windows) {
  const key = (name) => name.toLowerCase();
  const present = new Map([...files].map(([name, file]) => [key(name), file]));
  const system = new Set(windows.map(key));
  const missing = new Set();
  const reached = new Set(roots.map(key));
  for (const name of reached) {
    for (const library of importedNames(present.get(name)).keys()) {
      if (present.has(key(library))) reached.add(key(library));
      else if (!/^(api|ext)-ms-/i.test(library) && !system.has(key(library))) {
        missing.add(`${name} needs ${library}`);
      }
    }
  }
  return {
    missing: [...missing],
    unused: [...files.keys()].filter((name) => !reached.has(key(name))),
  };
}
