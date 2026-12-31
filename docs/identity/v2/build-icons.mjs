// Writes the icon artwork to icon/: node docs/identity/v2/build-icons.mjs
import fs from "node:fs";
import vm from "node:vm";

const here = new URL("./", import.meta.url);
const box = { window: {} };
vm.createContext(box);
for (const file of ["marks.js", "icon.js"])
  vm.runInContext(fs.readFileSync(new URL(file, here), "utf8"), box);
const { draw, cat, ground, svg } = box.window.LoafIcon;

const out = new URL("icon/", here);
fs.mkdirSync(out, { recursive: true });
const files = { "ground.svg": svg(ground()) };
for (const name of ["white", "silver"]) {
  files[`${name}.svg`] = svg(draw(name));
  files[`${name}-32.svg`] = svg(draw(name, 1));
  files[`${name}-16.svg`] = svg(draw(name, 2));
  // Without the ground, for the systems that want the two as separate layers.
  files[`${name}-cat.svg`] = svg(cat(name));
}
for (const [name, text] of Object.entries(files)) fs.writeFileSync(new URL(name, out), text);
console.log(Object.keys(files).join(", "));
